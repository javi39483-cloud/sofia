#!/usr/bin/env python3
"""SofIA · Pack de ecosistema OpenCode (exportar/importar).

Exporta las skills, agentes y definiciones MCP del OpenCode del
usuario a un .zip (`<nombre>.sofia-pack.zip` + manifest.json dentro),
con secretos REDACTADOS siempre (claves/tokens/env -> "<REDACTED>").
Los plugins se listan en el manifiesto pero NO viajan activos ni se
copian: son código que se ejecuta y quedan "por activar".

Importa en SofIA fusionando en el espacio de usuario
(~/.config/opencode/skills y la config de USUARIO, nunca el sistema):
- valida anti zip-slip (sin rutas absolutas ni ".."),
- muestra un plan JSON antes de aplicar (dos pasos --plan/--apply),
- snapshot previo de lo que vaya a pisar,
- MCP nuevos con permiso "ask"; los no portables (rutas Windows/.exe)
  se marcan y NO se fusionan en la config activa.

CLI:
    sofia_pack.py export [--src DIR] --out pack.zip
    sofia_pack.py export [--src DIR] --plan          (sin escribir)
    sofia_pack.py import pack.zip [--home DIR] --plan|--apply
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import sys
import zipfile
from datetime import datetime
from pathlib import Path

REDACTED = "<REDACTED>"
SECRET_KEY_RE = re.compile(r"(api[_-]?key|token|secret|password|passwd|authorization|credential|private[_-]?key|access[_-]?key)", re.I)
SECRET_TEXT_RES = [
    re.compile(r"sk-[A-Za-z0-9_\-]{8,}"),
    re.compile(r"gh[pousr]_[A-Za-z0-9]{8,}"),
    re.compile(r"AKIA[0-9A-Z]{16}"),
    re.compile(r"(?i)bearer\s+[A-Za-z0-9._\-]+"),
]


def redact_obj(obj, key_hint=""):
    if isinstance(obj, dict):
        out = {}
        for k, v in obj.items():
            kl = str(k).lower()
            if kl == "env" and isinstance(v, dict):
                out[k] = {ek: REDACTED for ek in v}
            elif SECRET_KEY_RE.search(kl):
                out[k] = REDACTED
            else:
                out[k] = redact_obj(v, kl)
        return out
    if isinstance(obj, list):
        return [redact_obj(v, key_hint) for v in obj]
    if isinstance(obj, str):
        s = obj
        for rx in SECRET_TEXT_RES:
            s = rx.sub(REDACTED, s)
        return s
    return obj


def redact_text(text: str) -> str:
    s = text
    for rx in SECRET_TEXT_RES:
        s = rx.sub(REDACTED, s)
    return s


def strip_jsonc(text: str) -> str:
    """Quita comentarios // y /* */ y comas finales (config jsonc)."""
    out = []
    i = 0
    in_str = False
    esc = False
    while i < len(text):
        c = text[i]
        if in_str:
            out.append(c)
            if esc:
                esc = False
            elif c == "\\":
                esc = True
            elif c == '"':
                in_str = False
            i += 1
            continue
        if c == '"':
            in_str = True
            out.append(c)
            i += 1
            continue
        if c == "/" and i + 1 < len(text) and text[i + 1] == "/":
            while i < len(text) and text[i] != "\n":
                i += 1
            continue
        if c == "/" and i + 1 < len(text) and text[i + 1] == "*":
            i += 2
            while i + 1 < len(text) and not (text[i] == "*" and text[i + 1] == "/"):
                i += 1
            i += 2
            continue
        out.append(c)
        i += 1
    s = "".join(out)
    s = re.sub(r",\s*([}\]])", r"\1", s)
    return s


def load_opencode_config(src: Path) -> dict:
    for name in ("opencode.jsonc", "opencode.json"):
        f = src / name
        if f.is_file():
            try:
                return json.loads(strip_jsonc(f.read_text(encoding="utf-8")))
            except (ValueError, OSError):
                return {}
    return {}


def collect_pack(src: Path) -> dict:
    """src = dir tipo ~/.config/opencode -> (files dict, manifest)."""
    src = Path(src)
    cfg = load_opencode_config(src)
    files = {}  # arcname -> bytes

    def add_skill(skill_dir: Path):
        sid = skill_dir.name
        for f in sorted(skill_dir.rglob("*")):
            if f.is_file() and f.suffix.lower() in (".md", ".txt", ".json"):
                arc = "skills/%s/%s" % (sid, f.relative_to(skill_dir))
                try:
                    text = f.read_text(encoding="utf-8", errors="replace")
                except OSError:
                    continue
                files[arc] = redact_text(text).encode("utf-8")

    skills = []
    skills_root = src / "skills"
    if skills_root.is_dir():
        for d in sorted(p for p in skills_root.iterdir() if p.is_dir()):
            if (d / "SKILL.md").is_file():
                skills.append(d.name)
                add_skill(d)

    agents = []
    agents_root = src / "agents"
    if agents_root.is_dir():
        for f in sorted(agents_root.rglob("*")):
            if f.is_file() and f.suffix.lower() in (".md", ".json", ".jsonc"):
                arc = "agents/%s" % f.relative_to(agents_root)
                try:
                    text = f.read_text(encoding="utf-8", errors="replace")
                except OSError:
                    continue
                agents.append(str(f.relative_to(agents_root)))
                files[arc] = redact_text(text).encode("utf-8")
    if isinstance(cfg.get("agent"), dict):
        for aname in sorted(cfg["agent"]):
            agents.append("agent:%s" % aname)

    mcp_cfg = cfg.get("mcp") if isinstance(cfg.get("mcp"), dict) else {}
    mcp = []
    for name in sorted(mcp_cfg):
        entry = mcp_cfg[name]
        portable, reason = mcp_portable(entry if isinstance(entry, dict) else {})
        mcp.append({"name": name, "portable": portable, "reason": reason,
                    "type": (entry.get("type") if isinstance(entry, dict) else None)})

    plugins = []
    raw_plugins = cfg.get("plugin") or []
    if isinstance(raw_plugins, list):
        for p in raw_plugins:
            plugins.append({"name": str(p), "status": "inactive-manifest-only"})

    manifest = {
        "format": "sofia-pack-1",
        "name": "sofia-ia-pack",
        "created_at": datetime.now().isoformat(timespec="seconds"),
        "redacted": True,
        "redaction_note": "Claves/tokens/valores env reemplazados por <REDACTED> al exportar. En SofIA cada usuario pone SU clave una vez.",
        "skills": skills,
        "agents": agents,
        "mcp": mcp,
        "plugins": plugins,
    }
    if mcp_cfg:
        files["mcp.json"] = json.dumps(redact_obj(mcp_cfg), indent=2,
                                       ensure_ascii=False).encode("utf-8")
    return files, manifest, redact_obj(cfg)


def mcp_portable(entry: dict):
    """(portable, reason): remoto (url) o comando portable (npx/uvx/binario)."""
    if not isinstance(entry, dict):
        return False, "definición no es objeto"
    if entry.get("url"):
        return True, "remoto (url)"
    cmd = entry.get("command")
    tokens = []
    if isinstance(cmd, list):
        tokens = [str(t) for t in cmd]
    elif isinstance(cmd, str):
        tokens = cmd.split()
    if not tokens:
        return False, "sin comando ni url"
    head = tokens[0]
    head_l = head.lower()
    base = head_l.replace("\\", "/").rsplit("/", 1)[-1]
    if (re.match(r"^[A-Za-z]:", head) or "\\" in head
            or base in ("cmd", "cmd.exe", "powershell", "powershell.exe",
                        "pwsh", "pwsh.exe")
            or base.endswith((".bat", ".cmd", ".ps1", ".exe"))):
        return False, "comando Windows no portable: %s" % head
    if head in ("npx", "uvx", "node", "python3", "python", "deno", "bunx") or "/" not in head or head.startswith("/usr/"):
        return True, "comando portable"
    return True, "comando local Linux"


def do_export(src: Path, out: Path | None, plan_only: bool) -> dict:
    files, manifest, _cfg = collect_pack(src)
    if plan_only or out is None:
        return {"ok": True, "mode": "plan", "manifest": manifest,
                "files": sorted(files)}
    out = Path(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest, indent=2, ensure_ascii=False))
        for arc, data in sorted(files.items()):
            z.writestr(arc, data)
    return {"ok": True, "mode": "export", "out": str(out),
            "manifest": manifest, "files": sorted(files)}


def check_zip_safe(zf: zipfile.ZipFile) -> list[str]:
    bad = []
    for info in zf.infolist():
        name = info.filename
        if name.startswith("/") or name.startswith("\\") or re.match(r"^[A-Za-z]:", name):
            bad.append(name)
            continue
        parts = Path(name).parts
        if ".." in parts or any(p.startswith("/") for p in parts):
            bad.append(name)
    return bad


def build_plan(zip_path: Path, home: Path) -> dict:
    with zipfile.ZipFile(zip_path) as zf:
        bad = check_zip_safe(zf)
        if bad:
            return {"ok": False, "error": "zip rechazado (rutas inseguras): %s" % bad,
                    "unsafe": bad}
        try:
            manifest = json.loads(zf.read("manifest.json").decode("utf-8"))
        except (KeyError, ValueError, UnicodeDecodeError) as exc:
            return {"ok": False, "error": "manifest.json inválido: %s" % exc}
        names = zf.namelist()
    skills_root = home / ".config/opencode/skills"
    plan_skills = []
    for sid in manifest.get("skills", []):
        plan_skills.append({"id": sid,
                            "dest": str(skills_root / sid),
                            "exists": (skills_root / sid).is_dir(),
                            "action": "overwrite-with-snapshot" if (skills_root / sid).is_dir() else "install"})
    mcp_defs = {}
    with zipfile.ZipFile(zip_path) as zf:
        if "mcp.json" in zf.namelist():
            try:
                mcp_defs = json.loads(zf.read("mcp.json").decode("utf-8"))
            except (ValueError, UnicodeDecodeError):
                mcp_defs = {}
    plan_mcp = []
    for name in sorted(mcp_defs):
        entry = mcp_defs[name] if isinstance(mcp_defs[name], dict) else {}
        portable, reason = mcp_portable(entry)
        plan_mcp.append({"name": name, "portable": portable, "reason": reason,
                         "permission": "ask" if portable else "skip-nonportable"})
    return {"ok": True, "manifest": manifest, "skills_plan": plan_skills,
            "mcp_plan": plan_mcp,
            "plugins_inactive": manifest.get("plugins", []),
            "entries": names[:200]}


def do_import(zip_path: Path, home: Path, apply: bool) -> dict:
    plan = build_plan(zip_path, home)
    if not plan["ok"]:
        return plan
    if not apply:
        return {**plan, "mode": "plan", "applied": False}
    # snapshot previo de lo que se pisa
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    snap = home / ".local/share/sofia/snapshots" / ("pack-%s" % stamp)
    files_dir = snap / "files"
    files_dir.mkdir(parents=True, exist_ok=True)
    ocfg = home / ".config/opencode"
    user_cfg_path = ocfg / "opencode.json"
    if user_cfg_path.is_file():
        shutil.copy2(user_cfg_path, files_dir / "opencode.json")
    notes = []
    skills_root = ocfg / "skills"
    with zipfile.ZipFile(zip_path) as zf:
        for info in zf.infolist():
            name = info.filename
            if name.startswith("skills/") and not name.endswith("/"):
                dest = ocfg / name
                # re-validar destino (plan ya validó el zip)
                parts = dest.resolve(strict=False).relative_to(home.resolve(strict=False)).parts
                if ".." in name.split("/"):
                    continue
                if dest.is_file():
                    rel = "_".join(parts[-3:])
                    shutil.copy2(dest, files_dir / rel)
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(zf.read(name))
                notes.append("skill file %s" % name)
        # MCP: fusionar solo portables, permiso ask
        portable_names = [m["name"] for m in plan["mcp_plan"] if m["portable"]]
        if "mcp.json" in zf.namelist():
            mcp_defs = json.loads(zf.read("mcp.json").decode("utf-8"))
            cfg = {}
            if user_cfg_path.is_file():
                try:
                    cfg = json.loads(strip_jsonc(user_cfg_path.read_text(encoding="utf-8")))
                except ValueError:
                    cfg = {}
            mcp_block = cfg.get("mcp") if isinstance(cfg.get("mcp"), dict) else {}
            for name in portable_names:
                entry = dict(mcp_defs.get(name, {}))
                entry["_sofia_permission"] = "ask"
                mcp_block[name] = entry
                notes.append("mcp '%s' fusionado (permiso ask)" % name)
            for m in plan["mcp_plan"]:
                if not m["portable"]:
                    notes.append("mcp '%s' NO fusionado: %s" % (m["name"], m["reason"]))
            cfg["mcp"] = mcp_block
            ocfg.mkdir(parents=True, exist_ok=True)
            if not user_cfg_path.is_file():
                # base mínima válida; la policy del sistema sigue mandando
                cfg.setdefault("$schema", "https://opencode.ai/config.json")
            tmp = user_cfg_path.with_suffix(".json.tmp")
            tmp.write_text(json.dumps(cfg, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
            tmp.replace(user_cfg_path)
        # agentes como archivos
        for info in zf.infolist():
            name = info.filename
            if name.startswith("agents/") and not name.endswith("/"):
                dest = ocfg / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(zf.read(name))
                notes.append("agent file %s" % name)
    record = {"imported_at": datetime.now().isoformat(timespec="seconds"),
              "pack": str(zip_path), "snapshot": str(snap),
              "mcp_ask": [m["name"] for m in plan["mcp_plan"] if m["portable"]],
              "plugins_inactive": plan["plugins_inactive"], "notes": notes}
    ocfg.mkdir(parents=True, exist_ok=True)
    (ocfg / "sofia-pack-import.json").write_text(
        json.dumps(record, indent=2, ensure_ascii=False), encoding="utf-8")
    # manifest propio del snapshot del pack (distinto del de ops; sirve
    # de registro y deja claro que undo de ops no lo toma como suyo)
    (snap / "manifest.json").write_text(json.dumps(
        {"type": "sofia-pack-import", "imported_at": record["imported_at"],
         "pack": str(zip_path), "notes": notes},
        indent=2, ensure_ascii=False), encoding="utf-8")
    return {**plan, "mode": "apply", "applied": True, "snapshot": str(snap),
            "notes": notes}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="sofia_pack.py", description="SofIA · pack OpenCode")
    sub = ap.add_subparsers(dest="cmd", required=True)
    e = sub.add_parser("export")
    e.add_argument("--src", type=Path, default=Path.home() / ".config/opencode")
    e.add_argument("--out", type=Path, default=None)
    e.add_argument("--plan", action="store_true")
    i = sub.add_parser("import")
    i.add_argument("zip", type=Path)
    i.add_argument("--home", type=Path, default=Path.home())
    g = i.add_mutually_exclusive_group(required=True)
    g.add_argument("--plan", action="store_true")
    g.add_argument("--apply", action="store_true")
    args = ap.parse_args(argv)
    try:
        if args.cmd == "export":
            r = do_export(args.src, args.out, args.plan)
        else:
            r = do_import(args.zip, args.home, args.apply)
    except (OSError, zipfile.BadZipFile, ValueError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return 1
    print(json.dumps(r, ensure_ascii=False, indent=2))
    return 0 if r.get("ok") else 2


if __name__ == "__main__":
    sys.exit(main())
