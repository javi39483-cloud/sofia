#!/usr/bin/env python3
"""Sofia/Genesis apps-model generator (Task 4 foundation).

Scans XDG .desktop files (system dirs first, then user dirs with
precedence) and emits a deterministic JSON model shipped in the image
at /usr/share/sofia/apps.json. Tasks 5-7 (Shell UI) consume this model.

Model format (schema version 1):
  {"version": 1, "count": N, "apps": [
      {"id": ..., "name": ..., "name_es": ...|null, "argv": [...],
       "icon": ..., "categories": [...], "terminal": bool,
       "desktop_file": ...}, ... sorted by id ...]}

Precedence: directories are processed in order given (system first,
user last); a later entry with the same desktop-id (filename stem,
subdirectory separators become '-') replaces the earlier one.
NoDisplay=true or Hidden=true in ANY layer hides/removes that id
(XDG behaviour: a user copy with NoDisplay=true hides the system app).

Skipped entries: Type != Application, missing/empty Name, missing
Exec, or Exec that fails shlex tokenisation.

Field-code policy for Exec (documented, deterministic):
  The Exec line is tokenised with shlex (POSIX). Field codes:
    %f %F %u %U  standalone token -> dropped (foundation launcher
                  starts apps without files/URLs; callers may append
                  extra args via `sofia-launch <id> <extra...>`)
    %i           standalone token -> dropped (would be `--icon <icon>`;
                  the console launcher does not pass it)
    %c           -> app Name (standalone or embedded)
    %k           -> path of the .desktop file (standalone or embedded)
    %%           -> literal %
  Embedded file codes (e.g. --opt=%f): the code substring is removed;
  the token is kept if anything remains, dropped if it becomes empty.
  A leading `env VAR=val ...` prefix is preserved verbatim in argv.

Determinism: apps sorted by id, fixed key order, no timestamps;
identical inputs produce byte-identical output across runs.
"""
import argparse
import json
import shlex
import sys
from pathlib import Path

SCHEMA_VERSION = 1
FILE_CODES = ("%f", "%F", "%u", "%U")
# Task 8: originals replaced by the sofia-archivos / sofia-ajustes /
# sofia-fotos launchers must not appear in the apps model / shell grid.
# The plan set is org.kde.dolphin / org.kde.systemsettings /
# org.kde.gwenview; on bookworm (Plasma 5) there is no
# org.kde.systemsettings.desktop -- the shipped settings originals are
# kdesystemsettings.desktop (systemsettings5) and systemsettings.desktop
# (systemsettings), both verified present in the pre-Task-8 ISO apps.json,
# so both are skipped too (otherwise the grid still shows them).
SKIP_FILES = {"org.kde.dolphin.desktop", "org.kde.systemsettings.desktop",
              "org.kde.gwenview.desktop", "kdesystemsettings.desktop",
              "systemsettings.desktop", "sofia-wine-exe.desktop",
              "sofia-wine-msi.desktop", "sofia-apk.desktop"}


def parse_desktop_entry(text):
    """Return dict of the [Desktop Entry] section (first '=' split)."""
    entry = {}
    in_entry = False
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            in_entry = line == "[Desktop Entry]"
            continue
        if in_entry and "=" in line:
            key, _, value = line.partition("=")
            entry[key.strip()] = value.strip()
    return entry


def expand_exec(exec_line, name, desktop_path, icon):
    """Tokenise Exec per the documented field-code policy. None on error."""
    try:
        tokens = shlex.split(exec_line, posix=True)
    except ValueError:
        return None
    argv = []
    for tok in tokens:
        if tok in FILE_CODES or tok == "%i":
            continue
        if tok == "%c":
            argv.append(name)
            continue
        if tok == "%k":
            argv.append(str(desktop_path))
            continue
        out = tok.replace("%%", "\x00")
        for code in FILE_CODES + ("%i",):
            out = out.replace(code, "")
        out = out.replace("%c", name).replace("%k", str(desktop_path))
        out = out.replace("\x00", "%")
        if out:
            argv.append(out)
    return argv


def _is_true(value):
    return value.strip().lower() == "true"


def app_from_file(path):
    """Parse one .desktop file -> (id, app|None, hidden_bool)."""
    rel = path.name[:-len(".desktop")] if path.name.endswith(".desktop") else path.stem
    app_id = rel
    try:
        text = path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return app_id, None, False
    e = parse_desktop_entry(text)
    if e.get("Type", "Application") != "Application":
        return app_id, None, False
    if _is_true(e.get("Hidden", "")) or _is_true(e.get("NoDisplay", "")):
        return app_id, None, True
    name = e.get("Name", "").strip()
    exec_line = e.get("Exec", "").strip()
    if not name or not exec_line:
        return app_id, None, False
    argv = expand_exec(exec_line, name, path, e.get("Icon", ""))
    if not argv:
        return app_id, None, False
    app = {
        "id": app_id,
        "name": name,
        "name_es": (e.get("Name[es]", "").strip() or None),
        "argv": argv,
        "icon": e.get("Icon", "").strip(),
        "categories": [c.strip() for c in e.get("Categories", "").split(";") if c.strip()],
        "terminal": _is_true(e.get("Terminal", "")),
        "desktop_file": str(path),
    }
    return app_id, app, False


def collect(directories):
    """Directories in precedence order (later overrides earlier)."""
    apps = {}
    for directory in directories:
        base = Path(directory)
        if not base.is_dir():
            continue
        for path in sorted(base.glob("*.desktop")):
            if path.name in SKIP_FILES:
                continue
            app_id, app, hidden = app_from_file(path)
            if hidden:
                apps.pop(app_id, None)
            elif app is not None:
                apps[app_id] = app
    return [apps[k] for k in sorted(apps)]


def build_model(directories):
    apps = collect(directories)
    return {"version": SCHEMA_VERSION, "count": len(apps), "apps": apps}


def render(model):
    return json.dumps(model, ensure_ascii=False, indent=2) + "\n"


def main(argv=None):
    ap = argparse.ArgumentParser(description="Sofia apps-model generator")
    ap.add_argument("system_dir", nargs="?", default="/usr/share/applications",
                    help="system applications dir (default %(default)s)")
    ap.add_argument("output", nargs="?", default="/usr/share/sofia/apps.json",
                    help="output JSON path (default %(default)s)")
    ap.add_argument("--user-dir", action="append", default=[],
                    help="extra applications dir with override precedence (repeatable)")
    args = ap.parse_args(argv)
    directories = [args.system_dir] + list(args.user_dir)
    model = build_model(directories)
    out = Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(render(model), encoding="utf-8")
    print("apps-model: %d apps -> %s" % (model["count"], out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
