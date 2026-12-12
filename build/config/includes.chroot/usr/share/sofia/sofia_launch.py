#!/usr/bin/env python3
"""Sofia launcher (Task 4 foundation, console contract).

Reads the build-time apps model (/usr/share/sofia/apps.json, generated
by generate_apps_model.py) and merges runtime user-local entries from
~/.local/share/applications (local overrides win). Launches via
os.execvp with the argv array from the model: NO shell is involved,
so no shell injection is possible.

Contract:
  sofia-launch <id-or-name> [extra-args...]   launch (extra args appended)
  sofia-launch --list                         list "id<TAB>name<TAB>argv0"
  sofia-launch --search <query>               case-insensitive substring
                                              search over id/name/name_es
  sofia-launch --help
Exit codes: 0 ok / 2 not-found (or ambiguous) / 1 usage or exec error.
"""
import json
import os
import sys
from pathlib import Path

APPS_JSON = os.environ.get("SOFIA_APPS_JSON", "/usr/share/sofia/apps.json")
TOOLS_DIR = "/usr/share/sofia/tools"
USAGE = """uso: sofia-launch <id-o-nombre> [args...]
     sofia-launch --list
     sofia-launch --search <consulta>
salida: 0 ok · 2 no encontrado/ambiguo · 1 uso/error"""


def load_apps():
    apps = {}
    try:
        model = json.loads(Path(APPS_JSON).read_text(encoding="utf-8"))
        for app in model.get("apps", []):
            apps[app["id"]] = app
    except (OSError, ValueError, KeyError):
        pass
    # Runtime user-local overrides (best-effort; shipped generator).
    local = Path.home() / ".local" / "share" / "applications"
    if local.is_dir():
        try:
            sys.path.insert(0, TOOLS_DIR)
            import generate_apps_model as gen  # noqa: E402
            for app in gen.collect([str(local)]):
                apps[app["id"]] = app
            # honour Hidden/NoDisplay user overrides removing system apps
            for f in local.glob("*.desktop"):
                app_id, app, hidden = gen.app_from_file(f)
                if hidden:
                    apps.pop(app_id, None)
        except Exception:
            pass
    return [apps[k] for k in sorted(apps)]


def fmt(app):
    return "%s\t%s\t%s" % (app["id"], app["name"], app["argv"][0] if app.get("argv") else "")


def find(apps, query):
    q = query.lower()
    for app in apps:
        if app["id"].lower() == q:
            return app, None
    exact = [a for a in apps if a["name"].lower() == q
             or (a.get("name_es") or "").lower() == q]
    if len(exact) == 1:
        return exact[0], None
    if len(exact) > 1:
        return None, exact
    sub = [a for a in apps if q in a["id"].lower() or q in a["name"].lower()
           or q in (a.get("name_es") or "").lower()]
    if len(sub) == 1:
        return sub[0], None
    return None, sub


def main(argv):
    args = argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(USAGE, file=sys.stderr if not args else sys.stdout)
        return 1 if not args else 0
    apps = load_apps()
    if args[0] == "--list":
        if len(args) != 1:
            print(USAGE, file=sys.stderr)
            return 1
        for app in apps:
            print(fmt(app))
        return 0
    if args[0] == "--search":
        if len(args) != 2:
            print(USAGE, file=sys.stderr)
            return 1
        q = args[1].lower()
        hits = [a for a in apps if q in a["id"].lower() or q in a["name"].lower()
                or q in (a.get("name_es") or "").lower()
                or any(q in c.lower() for c in a.get("categories", []))]
        for app in hits:
            print(fmt(app))
        return 0 if hits else 2
    if args[0].startswith("-"):
        print(USAGE, file=sys.stderr)
        return 1
    app, candidates = find(apps, args[0])
    if app is None:
        print("sofia-launch: no encontrado: %s" % args[0], file=sys.stderr)
        for cand in (candidates or [])[:10]:
            print("  %s" % fmt(cand), file=sys.stderr)
        return 2
    full_argv = list(app["argv"]) + args[1:]
    try:
        os.execvp(full_argv[0], full_argv)
    except (OSError, IndexError) as exc:
        print("sofia-launch: error ejecutando %s: %s" % (full_argv[:1], exc),
              file=sys.stderr)
        return 1
    return 0  # unreachable on successful exec


if __name__ == "__main__":
    sys.exit(main(sys.argv))
