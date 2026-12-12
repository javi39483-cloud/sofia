#!/usr/bin/env python3
"""SofIA · Motor de operaciones (Task 12).

El agente OpenCode (sin shell ni edición directa, ver la policy de
sistema /etc/opencode/opencode.jsonc) solo puede PROPONER operaciones
como JSON. Este motor es el único camino de aplicación:

    propuesta -> validate() -> snapshot() -> apply() -> (undo())

Reglas duras (validate las impone; apply re-valida antes de tocar nada):
- kwriteconfig {file, group, key, value}: file bajo $HOME, nunca
  kdeglobals, nunca rutas denegadas (.ssh/.gnupg/*.env).
- plasma_apply {tool, arg}: tool en {colorscheme, desktoptheme,
  wallpaperimage} (binarios plasma-apply-* argv, sin shell).
- write_file {path, content}: bajo $HOME, <= 32768 bytes.
- mkdir {path}: bajo $HOME.
- run_helper {name, args}: name en {pwa_gen, make_icon, make_wallpaper}.
- sofia_config {patch}: fusiona ~/.config/sofia/shell.json.
Todo lo absoluto fuera de $HOME (/usr, /etc...) y todo ".." que escape
se rechaza siempre.

Snapshot: ~/.local/share/sofia/snapshots/<ts>-<slug>/manifest.json con
copias previas (files/), lista de creados y valores previos de
kwriteconfig/plasma/sofia_config. undo() restaura copias, borra lo
creado y reaplica valores previos (o borra la clave si no había).

CLI (JSON por stdout, pensado para el puente C++ de la Shell):
    sofia_ops.py validate <proposal.json|->
    sofia_ops.py apply    <proposal.json|->
    sofia_ops.py undo     <snapshot-dir>|--last
    sofia_ops.py snapshots
    sofia_ops.py teach-start [--label X]
    sofia_ops.py teach-stop <dir> [--name "..."] [--save]
    sofia_ops.py teach-save <dir>
    sofia_ops.py teach-list
    sofia_ops.py imitate <skill> <carpeta> [--apply]

Enseñar por ejemplo (Task 12, v1 determinista, sin grabar teclas ni
agente): teach-start captura un indice base de las carpetas de usuario
permitidas; el usuario hace la tarea; teach-stop calcula el diff
(creado/borrado/movido/modificado) y lo generaliza con placeholders
{{CARPETA}}/{{HOME}} a una receta de ops + SKILL de usuario
(~/.config/opencode/skills/ensenada-<slug>/). Imitar instancia la
receta en otra carpeta y pasa por el mismo circuito
validar->diff->confirmar->snapshot->aplicar->deshacer.
"""
from __future__ import annotations

import argparse
import configparser
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

MAX_WRITE_BYTES = 32768
DENIED_PARTS = {".ssh", ".gnupg"}
PLASMA_TOOLS = {
    "colorscheme": "plasma-apply-colorscheme",
    "desktoptheme": "plasma-apply-desktoptheme",
    "wallpaperimage": "plasma-apply-wallpaperimage",
}
HELPERS = {"pwa_gen", "make_icon", "make_wallpaper"}
SNAP_ROOT = Path(".local/share/sofia/snapshots")


# ---------------------------------------------------------------- rutas
def home_dir() -> Path:
    return Path(os.environ.get("HOME") or str(Path.home())).expanduser()


def resolve_under_home(raw: str, home: Path) -> Path:
    """Ruta de usuario -> Path absoluto bajo home, o ValueError."""
    if not isinstance(raw, str) or not raw.strip():
        raise ValueError("ruta vacía")
    if "\x00" in raw or "\n" in raw:
        raise ValueError("ruta con caracteres de control: %r" % raw)
    p = Path(raw).expanduser()
    if not p.is_absolute():
        p = home / p
    # Sin seguir el truco de "..": resolvemos y exigimos bajo home.
    p = Path(os.path.normpath(str(p)))
    try:
        p.resolve(strict=False)
    except (OSError, RuntimeError):
        pass
    resolved = p.resolve(strict=False) if hasattr(p, "resolve") else p
    home_r = home.resolve(strict=False)
    try:
        resolved.relative_to(home_r)
    except ValueError:
        raise ValueError("ruta fuera de la carpeta personal: %r" % raw)
    parts = {part for part in resolved.relative_to(home_r).parts}
    if parts & DENIED_PARTS:
        raise ValueError("ruta denegada (.ssh/.gnupg): %r" % raw)
    return resolved


def is_env_file(p: Path) -> bool:
    return p.name == ".env" or p.name.endswith(".env")


# ---------------------------------------------------------------- INI
def ini_read(path: Path, group: str, key: str):
    """Valor previo de una clave INI estilo KDE, o None si no existe."""
    if not path.is_file():
        return None
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None
    current = None
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("[") and s.endswith("]"):
            current = s[1:-1].strip()
        elif current == group and "=" in s and not s.startswith(("#", ";")):
            k, _, v = s.partition("=")
            if k.strip() == key:
                return v.strip()
    return None


def ini_write(path: Path, group: str, key: str, value) -> None:
    """Escribe/borra una clave INI sin tocar el resto del archivo.
    Solo se usa como respaldo cuando kwriteconfig5 no está (host tests);
    en el guest manda el binario real (argv, sin shell)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = []
    if path.is_file():
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    out = []
    in_group = False
    done = False
    for line in lines:
        s = line.strip()
        if s.startswith("[") and s.endswith("]"):
            if in_group and not done and value is not None:
                out.append("%s=%s" % (key, value))
                done = True
            in_group = (s[1:-1].strip() == group)
            out.append(line)
            continue
        if in_group and not done and "=" in s and not s.startswith(("#", ";")):
            k = s.partition("=")[0].strip()
            if k == key:
                done = True
                if value is not None:
                    out.append("%s=%s" % (key, value))
                continue  # None => borrar la clave
        out.append(line)
    if in_group and not done and value is not None:
        out.append("%s=%s" % (key, value))
        done = True
    if not in_group and not done and value is not None:
        out.append("[%s]" % group)
        out.append("%s=%s" % (key, value))
        done = True
    path.write_text("\n".join(out) + ("\n" if out else ""), encoding="utf-8")


def kwriteconfig_apply(path: Path, group: str, key: str, value) -> dict:
    exe = shutil.which("kwriteconfig5")
    if exe:
        args = [exe, "--file", str(path), "--group", group, "--key", key]
        if value is None:
            args.append("--delete")
            args.append("")
        else:
            args.append(str(value))
        try:
            r = subprocess.run(args, capture_output=True, text=True, timeout=15)
            if r.returncode == 0:
                return {"rc": 0, "via": "kwriteconfig5",
                        "stderr": (r.stderr or "")[-400:]}
            # binario presente pero falló (p.ej. sin sesión): respaldo INI
            ini_write(path, group, key, value)
            return {"rc": 0, "via": "ini-fallback",
                    "stderr": "kwriteconfig5 rc=%d; respaldo INI" % r.returncode}
        except (subprocess.TimeoutExpired, OSError) as exc:
            # En un chroot pelado kwriteconfig5 puede colgarse esperando
            # lock/sesión (spike 2026-12-11); en la sesión real manda el
            # binario, pero nunca dejamos la acción colgada.
            ini_write(path, group, key, value)
            return {"rc": 0, "via": "ini-fallback",
                    "stderr": "kwriteconfig5 no respondió (%s); respaldo INI" % type(exc).__name__}
    ini_write(path, group, key, value)
    return {"rc": 0, "via": "ini-fallback", "stderr": ""}


def plasma_prior(tool: str, home: Path):
    """Mejor esfuerzo: tema actual legible desde la config del usuario."""
    if tool == "colorscheme":
        return ini_read(home / ".config/kdeglobals", "General", "ColorScheme")
    if tool == "desktoptheme":
        return ini_read(home / ".config/plasmarc", "Theme", "name")
    return None


# ---------------------------------------------------------------- helpers
def _gradient_png(dest: Path, top, bottom, size=(256, 256), letter=None,
                  radius_ratio=0.24):
    from PIL import Image, ImageDraw, ImageFont  # type: ignore
    w, h = size
    grad = Image.new("RGB", (w, h))
    for y in range(h):
        t = y / float(max(1, h - 1))
        color = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        for x in range(w):
            grad.putpixel((x, y), color)
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    if radius_ratio:
        mask = Image.new("L", (w, h), 0)
        ImageDraw.Draw(mask).rounded_rectangle(
            [0, 0, w, h], radius=int(min(w, h) * radius_ratio), fill=255)
        img = Image.composite(grad.convert("RGBA"), img, mask)
    else:
        img = grad.convert("RGBA")
    if letter:
        font = None
        for cand in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                     "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
                     "/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf"):
            if Path(cand).exists():
                try:
                    font = ImageFont.truetype(cand, int(min(w, h) * 0.55))
                    break
                except Exception:
                    continue
        if font is None:
            try:
                font = ImageFont.load_default(size=int(min(w, h) * 0.55))
            except TypeError:
                font = ImageFont.load_default()
        draw = ImageDraw.Draw(img)
        bbox = draw.textbbox((0, 0), str(letter)[:1].upper(), font=font)
        tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
        draw.text(((w - tw) // 2 - bbox[0], (h - th) // 2 - bbox[1]),
                  str(letter)[:1].upper(), font=font, fill=(255, 255, 255, 255))
    dest.parent.mkdir(parents=True, exist_ok=True)
    img.save(dest, format="PNG")
    return dest


def _hex_to_rgb(v):
    v = str(v).strip().lstrip("#")
    if len(v) != 6:
        raise ValueError("color no válido: %r" % v)
    return tuple(int(v[i:i + 2], 16) for i in (0, 2, 4))


def helper_make_icon(args: dict, home: Path) -> Path:
    dest = resolve_under_home(args.get("dest", ""), home)
    color = args.get("color") or args.get("tint") or "verde"
    named = {"verde": (0x2E, 0xB8, 0x72), "green": (0x2E, 0xB8, 0x72),
             "azul": (0x38, 0x8C, 0xF8), "blue": (0x38, 0x8C, 0xF8),
             "violeta": (0x7A, 0x3F, 0xF2), "violet": (0x7A, 0x3F, 0xF2),
             "rojo": (0xE8, 0x4C, 0x5C), "red": (0xE8, 0x4C, 0x5C),
             "amarillo": (0xF2, 0xB8, 0x33), "yellow": (0xF2, 0xB8, 0x33)}
    if str(color).startswith("#"):
        top = _hex_to_rgb(color)
    else:
        top = named.get(str(color).lower(), (0x2E, 0xB8, 0x72))
    bottom = tuple(max(0, c - 50) for c in top)
    letter = args.get("letter") or args.get("text") or "S"
    return _gradient_png(dest, top, bottom, (256, 256), letter=str(letter))


def helper_make_wallpaper(args: dict, home: Path) -> Path:
    dest = resolve_under_home(args.get("dest", ""), home)
    colors = args.get("colors") or ["#388CF8", "#7A3FF2"]
    if not (isinstance(colors, list) and len(colors) == 2):
        raise ValueError("make_wallpaper: colors debe ser [c1, c2]")
    return _gradient_png(dest, _hex_to_rgb(colors[0]), _hex_to_rgb(colors[1]),
                         (1920, 1080), letter=None, radius_ratio=0)


def helper_pwa_gen(args: dict, home: Path) -> Path:
    tools = Path(__file__).resolve().parent
    script = tools / "pwa_gen.py"
    env = dict(os.environ)
    env["HOME"] = str(home)
    argv = [sys.executable, str(script), str(args["name"]), str(args["url"])]
    if args.get("out_dir"):
        argv += ["--out-dir", str(resolve_under_home(str(args["out_dir"]), home))]
    r = subprocess.run(argv, capture_output=True, text=True, timeout=60, env=env)
    if r.returncode != 0:
        raise RuntimeError("pwa_gen falló: %s" % (r.stderr or r.stdout)[-500:])
    first = (r.stdout or "").strip().splitlines()[0]
    return Path(first.strip())


# ---------------------------------------------------------------- validate
def _req_str(op: dict, key: str, errs: list, idx: int) -> str:
    v = op.get(key)
    if not isinstance(v, str) or v == "":
        errs.append("op[%d]: falta '%s' (texto no vacío)" % (idx, key))
        return ""
    return v


def validate_proposal(data, home: Path | None = None) -> dict:
    """proposal -> {ok, ops:[normalizadas], errors:[...]}"""
    home = home or home_dir()
    if isinstance(data, dict) and "ops" in data:
        raw = data["ops"]
    elif isinstance(data, dict) and "proposal" in data:
        raw = data["proposal"]
    else:
        raw = data
    errs: list[str] = []
    ops: list[dict] = []
    if not isinstance(raw, list) or not raw:
        return {"ok": False, "ops": [], "errors": ["la propuesta debe ser una lista 'ops' no vacía"]}
    for i, op in enumerate(raw):
        if not isinstance(op, dict):
            errs.append("op[%d]: no es un objeto" % i)
            continue
        # El modelo a veces emite "type" en vez de "op" (observado en
        # spike con big-pickle); se acepta como alias y se normaliza.
        kind = op.get("op") or op.get("type")
        try:
            if kind == "kwriteconfig":
                f = _req_str(op, "file", errs, i)
                g = _req_str(op, "group", errs, i)
                k = _req_str(op, "key", errs, i)
                if "value" not in op:
                    errs.append("op[%d]: falta 'value'" % i)
                    value = ""
                else:
                    value = str(op["value"])
                if f and g and k:
                    p = resolve_under_home(f, home)
                    if p.name == "kdeglobals":
                        raise ValueError("kwriteconfig nunca sobre kdeglobals")
                    if is_env_file(p):
                        raise ValueError("archivo denegado (.env): %r" % f)
                    allowed = (p.name == ".directory" or p.suffix in (".rc", ".conf", ".ini")
                               or ".config" in p.relative_to(home.resolve(strict=False)).parts)
                    if not allowed:
                        raise ValueError("kwriteconfig: archivo no permitido: %r" % f)
                    ops.append({"op": kind, "file": str(p), "group": g, "key": k,
                                "value": value})
            elif kind == "plasma_apply":
                tool = _req_str(op, "tool", errs, i)
                arg = _req_str(op, "arg", errs, i)
                if tool and tool not in PLASMA_TOOLS:
                    errs.append("op[%d]: tool plasma no permitido: %r (usa %s)"
                                % (i, tool, ", ".join(sorted(PLASMA_TOOLS))))
                elif arg:
                    if any(ord(c) < 32 for c in arg):
                        raise ValueError("arg con caracteres de control")
                    if tool == "wallpaperimage":
                        # imagen bajo $HOME, o fondo del sistema ya instalado
                        if arg.startswith("/usr/share/"):
                            pass
                        else:
                            resolve_under_home(arg, home)
                    elif not re.fullmatch(r"[A-Za-z0-9 _.\-]+", arg):
                        raise ValueError("arg de tema no válido: %r" % arg)
                    ops.append({"op": kind, "tool": tool, "arg": arg})
            elif kind == "write_file":
                pth = _req_str(op, "path", errs, i)
                content = op.get("content")
                if not isinstance(content, str):
                    errs.append("op[%d]: falta 'content' (texto)" % i)
                    content = ""
                limit = MAX_WRITE_BYTES
                mb = op.get("maxBytes")
                if isinstance(mb, int):
                    limit = min(limit, mb)
                if len(content.encode("utf-8")) > limit:
                    errs.append("op[%d]: content supera maxBytes=%d" % (i, limit))
                if pth:
                    p = resolve_under_home(pth, home)
                    if is_env_file(p):
                        raise ValueError("no se escriben archivos .env: %r" % pth)
                    ops.append({"op": kind, "path": str(p), "content": content})
            elif kind == "mkdir":
                pth = _req_str(op, "path", errs, i)
                if pth:
                    ops.append({"op": kind, "path": str(resolve_under_home(pth, home))})
            elif kind == "run_helper":
                name = _req_str(op, "name", errs, i)
                args = op.get("args") if isinstance(op.get("args"), dict) else {}
                if name and name not in HELPERS:
                    errs.append("op[%d]: helper no permitido: %r" % (i, name))
                elif name == "pwa_gen":
                    _req_str(args, "name", errs, i)
                    _req_str(args, "url", errs, i)
                    ops.append({"op": kind, "name": name, "args": args})
                elif name == "make_icon":
                    d = _req_str(args, "dest", errs, i)
                    if d:
                        args = dict(args)
                        args["dest"] = str(resolve_under_home(d, home))
                    ops.append({"op": kind, "name": name, "args": args})
                elif name == "make_wallpaper":
                    d = _req_str(args, "dest", errs, i)
                    if d:
                        args = dict(args)
                        args["dest"] = str(resolve_under_home(d, home))
                    ops.append({"op": kind, "name": name, "args": args})
            elif kind == "sofia_config":
                patch = op.get("patch")
                if not isinstance(patch, dict) or not patch:
                    errs.append("op[%d]: sofia_config necesita 'patch' {..} no vacío" % i)
                else:
                    ops.append({"op": kind, "patch": patch})
            elif kind == "move_file":
                src = _req_str(op, "from", errs, i)
                dst = _req_str(op, "to", errs, i)
                if src and dst:
                    pf = resolve_under_home(src, home)
                    pt = resolve_under_home(dst, home)
                    if "*" in str(pf.parent) or "*" in str(pt.parent):
                        raise ValueError("move_file: el * solo puede ir en el nombre del archivo")
                    if ("*" in pf.name) != ("*" in pt.name):
                        raise ValueError("move_file glob: origen y destino deben llevar * en el nombre")
                    if pf == pt:
                        raise ValueError("move_file: origen y destino son iguales")
                    if is_env_file(pf) or is_env_file(pt):
                        raise ValueError("move_file: no se mueven archivos .env: %r -> %r" % (src, dst))
                    ops.append({"op": kind, "from": str(pf), "to": str(pt)})
            elif kind == "delete_file":
                pth = _req_str(op, "path", errs, i)
                if pth:
                    p = resolve_under_home(pth, home)
                    if is_env_file(p):
                        raise ValueError("no se borran archivos .env: %r" % pth)
                    ops.append({"op": kind, "path": str(p)})
            else:
                errs.append("op[%d]: op no permitida: %r" % (i, kind))
        except ValueError as exc:
            errs.append("op[%d]: %s" % (i, exc))
    ok = not errs
    return {"ok": ok, "ops": ops if ok else [], "errors": errs}


def diff_text(ops: list[dict]) -> str:
    lines = []
    for n, op in enumerate(ops, 1):
        k = op["op"]
        if k == "kwriteconfig":
            lines.append("%d. kwriteconfig %s [%s] %s = %s"
                         % (n, op["file"], op["group"], op["key"], op["value"]))
        elif k == "plasma_apply":
            lines.append("%d. plasma_apply %s %s" % (n, op["tool"], op["arg"]))
        elif k == "write_file":
            content = op["content"]
            nbytes = len(content.encode("utf-8"))
            lines.append("%d. write_file %s (%d bytes)"
                         % (n, op["path"], nbytes))
            # Head del contenido (240 chars) con controles escapados: el
            # diff debe mostrar p.ej. lineas Exec= antes de aplicar.
            esc = []
            for c in content[:240]:
                if c == "\n":
                    esc.append("\\n")
                elif c == "\r":
                    esc.append("\\r")
                elif c == "\t":
                    esc.append("\\t")
                elif c == "\\":
                    esc.append("\\\\")
                elif ord(c) < 32 or ord(c) == 127:
                    esc.append("\\x%02x" % ord(c))
                else:
                    esc.append(c)
            head = "".join(esc)
            if len(content) > 240:
                head += "\u2026(%d bytes total)" % nbytes
            lines.append("    content: %s" % head)
        elif k == "mkdir":
            lines.append("%d. mkdir %s" % (n, op["path"]))
        elif k == "run_helper":
            lines.append("%d. run_helper %s %s" % (n, op["name"], json.dumps(op.get("args", {}), ensure_ascii=False)))
        elif k == "sofia_config":
            lines.append("%d. sofia_config patch %s" % (n, json.dumps(op["patch"], ensure_ascii=False)))
        elif k == "move_file":
            lines.append("%d. move_file %s -> %s" % (n, op["from"], op["to"]))
        elif k == "delete_file":
            lines.append("%d. delete_file %s" % (n, op["path"]))
        else:
            lines.append("%d. %s" % (n, k))
    return "\n".join(lines)


# ---------------------------------------------------------------- snapshot
def slugify(text: str) -> str:
    s = re.sub(r"[^a-z0-9]+", "-", str(text).lower()).strip("-")
    return s[:40] or "sofia"


def snapshot_dir(home: Path, label: str = "") -> Path:
    root = home / SNAP_ROOT
    root.mkdir(parents=True, exist_ok=True)
    now = datetime.now()
    # Milisegundos en el nombre: dos snapshots en el mismo segundo deben
    # ordenarse por creacion (bug real guest boot2/test host).
    ts = now.strftime("%Y%m%d-%H%M%S") + ("-%03d" % (now.microsecond // 1000))
    slug = slugify(label) if label else "sofia"
    d = root / ("%s-%s" % (ts, slug))
    n = 2
    while d.exists():
        d = root / ("%s-%s-%d" % (ts, slug, n))
        n += 1
    (d / "files").mkdir(parents=True)
    return d


def _copy_into(src: Path, snap: Path, idx: int) -> str:
    if not src.is_file():
        return ""
    rel = "files/%03d-%s" % (idx, src.name)
    shutil.copy2(src, snap / rel)
    return rel


def _expand_moves(op: dict):
    """move_file (con glob *.ext en el nombre) -> pares concretos."""
    pf = Path(op["from"])
    pt = Path(op["to"])
    if "*" not in pf.name:
        return [(pf, pt)]
    matches = sorted(p for p in pf.parent.glob(pf.name) if p.is_file())
    return [(m, pt.with_name(m.name)) for m in matches]


def take_snapshot(ops: list[dict], snap: Path, home: Path) -> dict:
    manifest = {"created_at": datetime.now().isoformat(timespec="seconds"),
                "ops": ops, "entries": [], "created": []}
    sofia_cfg = home / ".config/sofia/shell.json"
    for i, op in enumerate(ops, 1):
        k = op["op"]
        if k == "kwriteconfig":
            p = Path(op["file"])
            manifest["entries"].append({
                "type": "kwriteconfig", "file": str(p), "group": op["group"],
                "key": op["key"], "prior": ini_read(p, op["group"], op["key"]),
                "existed": p.is_file(), "copy": _copy_into(p, snap, i) if p.is_file() else ""})
            if not p.is_file():
                manifest["created"].append(str(p))
        elif k == "plasma_apply":
            manifest["entries"].append({
                "type": "plasma_apply", "tool": op["tool"], "arg": op["arg"],
                "prior": plasma_prior(op["tool"], home)})
        elif k == "write_file":
            p = Path(op["path"])
            existed = p.is_file()
            manifest["entries"].append({
                "type": "write_file", "path": str(p), "existed": existed,
                "copy": _copy_into(p, snap, i) if existed else ""})
            if not existed:
                manifest["created"].append(str(p))
        elif k == "mkdir":
            p = Path(op["path"])
            manifest["entries"].append({"type": "mkdir", "path": str(p),
                                        "existed": p.is_dir()})
            if not p.is_dir():
                manifest["created"].append(str(p))
        elif k == "run_helper":
            dest = None
            if op["name"] in ("make_icon", "make_wallpaper"):
                dest = Path(op["args"].get("dest", ""))
            manifest["entries"].append({
                "type": "run_helper", "name": op["name"], "args": op.get("args", {}),
                "dest": str(dest) if dest else None,
                "existed": bool(dest and dest.is_file()),
                "copy": _copy_into(dest, snap, i) if dest and dest.is_file() else ""})
            if dest and not dest.is_file():
                manifest["created"].append(str(dest))
            if op["name"] == "pwa_gen":
                # los archivos creados se anotan tras ejecutar (apply)
                manifest["entries"][-1]["created_after"] = True
        elif k == "sofia_config":
            manifest["entries"].append({
                "type": "sofia_config", "file": str(sofia_cfg),
                "existed": sofia_cfg.is_file(),
                "copy": _copy_into(sofia_cfg, snap, i) if sofia_cfg.is_file() else ""})
            if not sofia_cfg.is_file():
                manifest["created"].append(str(sofia_cfg))
        elif k == "move_file":
            for pf, pt in _expand_moves(op):
                idx = len(manifest["entries"]) + 1
                manifest["entries"].append({
                    "type": "move_file", "from": str(pf), "to": str(pt),
                    "existed_from": pf.is_file(), "existed_to": pt.is_file(),
                    "copy_from": _copy_into(pf, snap, idx) if pf.is_file() else "",
                    "copy_to": _copy_into(pt, snap, 1000 + idx) if pt.is_file() else ""})
                if not pt.is_file():
                    manifest["created"].append(str(pt))
        elif k == "delete_file":
            p = Path(op["path"])
            manifest["entries"].append({
                "type": "delete_file", "path": str(p), "existed": p.is_file(),
                "copy": _copy_into(p, snap, i) if p.is_file() else ""})
    (snap / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    return manifest


# ---------------------------------------------------------------- apply
def _deep_merge(base: dict, patch: dict) -> dict:
    out = dict(base)
    for k, v in patch.items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _deep_merge(out[k], v)
        else:
            out[k] = v
    return out


def apply_ops(ops: list[dict], home: Path) -> dict:
    label = ""
    for op in ops:
        if op["op"] == "write_file":
            label = Path(op["path"]).stem
            break
        if op["op"] == "kwriteconfig":
            label = Path(op["file"]).parent.name
            break
    snap = snapshot_dir(home, label or "sofia")
    manifest = take_snapshot(ops, snap, home)
    results = []
    sofia_cfg = home / ".config/sofia/shell.json"
    for op in ops:
        k = op["op"]
        try:
            if k == "kwriteconfig":
                r = kwriteconfig_apply(Path(op["file"]), op["group"], op["key"], op["value"])
                results.append({"op": k, "ok": r["rc"] == 0, **r})
            elif k == "plasma_apply":
                exe = PLASMA_TOOLS[op["tool"]]
                found = shutil.which(exe) or ("/usr/bin/" + exe if Path("/usr/bin/" + exe).exists() else None)
                if not found:
                    results.append({"op": k, "ok": False, "rc": -1,
                                    "stderr": "herramienta no instalada: %s" % exe})
                else:
                    r = subprocess.run([found, op["arg"]], capture_output=True,
                                       text=True, timeout=60)
                    results.append({"op": k, "ok": r.returncode == 0,
                                    "rc": r.returncode, "via": found,
                                    "stderr": (r.stderr or "")[-400:]})
            elif k == "write_file":
                p = Path(op["path"])
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text(op["content"], encoding="utf-8")
                results.append({"op": k, "ok": True, "rc": 0})
            elif k == "mkdir":
                Path(op["path"]).mkdir(parents=True, exist_ok=True)
                results.append({"op": k, "ok": True, "rc": 0})
            elif k == "run_helper":
                if op["name"] == "pwa_gen":
                    out = helper_pwa_gen(op["args"], home)
                    created = [str(out), str(out.parent / "icons" / (out.stem + ".png"))]
                    manifest["created"] += [c for c in created if Path(c).exists()]
                    results.append({"op": k, "ok": True, "rc": 0, "created": created})
                elif op["name"] == "make_icon":
                    helper_make_icon(op["args"], home)
                    results.append({"op": k, "ok": True, "rc": 0})
                else:
                    helper_make_wallpaper(op["args"], home)
                    results.append({"op": k, "ok": True, "rc": 0})
            elif k == "sofia_config":
                cur = {}
                if sofia_cfg.is_file():
                    try:
                        cur = json.loads(sofia_cfg.read_text(encoding="utf-8"))
                    except ValueError:
                        cur = {}
                sofia_cfg.parent.mkdir(parents=True, exist_ok=True)
                sofia_cfg.write_text(json.dumps(_deep_merge(cur, op["patch"]),
                                                indent=2, ensure_ascii=False) + "\n",
                                     encoding="utf-8")
                results.append({"op": k, "ok": True, "rc": 0})
            elif k == "move_file":
                pairs = _expand_moves(op)
                if not pairs:
                    results.append({"op": k, "ok": False, "rc": -1,
                                    "stderr": "sin coincidencias para el patron"})
                else:
                    for pf, pt in pairs:
                        pt.parent.mkdir(parents=True, exist_ok=True)
                        shutil.move(str(pf), str(pt))
                    results.append({"op": k, "ok": True, "rc": 0, "moved": len(pairs)})
            elif k == "delete_file":
                Path(op["path"]).unlink(missing_ok=True)
                results.append({"op": k, "ok": True, "rc": 0})
        except Exception as exc:  # noqa: BLE001 - el puente necesita JSON
            results.append({"op": k, "ok": False, "rc": -1, "stderr": str(exc)[-500:]})
    # reescribir manifest con creados tardíos (pwa_gen)
    (snap / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    return {"ok": all(r.get("ok") for r in results), "snapshot": str(snap),
            "applied": sum(1 for r in results if r.get("ok")),
            "results": results, "diff": diff_text(ops)}


# ---------------------------------------------------------------- undo
def undo_snapshot(snap: Path, home: Path) -> dict:
    mpath = snap / "manifest.json"
    if not mpath.is_file():
        return {"ok": False, "error": "snapshot sin manifest.json: %s" % snap}
    manifest = json.loads(mpath.read_text(encoding="utf-8"))
    notes = []
    # 1) restaurar / borrar en orden inverso
    for e in reversed(manifest.get("entries", [])):
        t = e.get("type")
        try:
            if t == "kwriteconfig":
                p = Path(e["file"])
                if e.get("copy"):
                    src = snap / e["copy"]
                    p.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(src, p)
                    notes.append("restaurado %s" % p)
                elif not e.get("existed"):
                    if p.is_file() and ini_read(p, e["group"], e["key"]) is None and p.stat().st_size == 0:
                        p.unlink(missing_ok=True)
                    else:
                        kwriteconfig_apply(p, e["group"], e["key"], None)
                        notes.append("clave borrada %s [%s] %s" % (p, e["group"], e["key"]))
                        # Si el archivo lo creó la acción y solo quedan
                        # encabezados de sección, borrarlo entero.
                        if p.is_file():
                            lines = [ln.strip() for ln in
                                     p.read_text(encoding="utf-8", errors="replace").splitlines()
                                     if ln.strip()]
                            if all(ln.startswith("[") and ln.endswith("]") for ln in lines):
                                p.unlink(missing_ok=True)
                                notes.append("archivo creado borrado %s" % p)
                else:
                    kwriteconfig_apply(p, e["group"], e["key"], e.get("prior"))
                    notes.append("valor previo reaplicado %s [%s] %s = %r"
                                 % (p, e["group"], e["key"], e.get("prior")))
            elif t in ("write_file", "sofia_config", "run_helper"):
                target = e.get("path") or e.get("file") or e.get("dest")
                if target and e.get("copy"):
                    src = snap / e["copy"]
                    Path(target).parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(src, target)
                    notes.append("restaurado %s" % target)
                elif target and not e.get("existed") and t == "write_file":
                    Path(target).unlink(missing_ok=True)
                    notes.append("borrado (creado por la acción) %s" % target)
                elif t == "run_helper" and target and not e.get("existed"):
                    Path(target).unlink(missing_ok=True)
                    notes.append("borrado (creado por la acción) %s" % target)
                elif t == "sofia_config" and not e.get("existed"):
                    Path(target).unlink(missing_ok=True)
                    notes.append("borrado (creado por la acción) %s" % target)
            elif t == "move_file":
                pf = Path(e["from"])
                pt = Path(e["to"])
                if e.get("copy_to"):
                    pt.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(snap / e["copy_to"], pt)
                    notes.append("destino previo restaurado %s" % pt)
                elif pt.exists():
                    pt.unlink(missing_ok=True)
                    notes.append("destino borrado (movido por la acción) %s" % pt)
                if e.get("copy_from"):
                    pf.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(snap / e["copy_from"], pf)
                    notes.append("origen restaurado %s" % pf)
            elif t == "delete_file":
                if e.get("copy"):
                    p = Path(e["path"])
                    p.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(snap / e["copy"], p)
                    notes.append("restaurado %s" % p)
            elif t == "plasma_apply":
                if e.get("prior"):
                    exe = PLASMA_TOOLS[e["tool"]]
                    found = shutil.which(exe) or ("/usr/bin/" + exe if Path("/usr/bin/" + exe).exists() else None)
                    if found:
                        subprocess.run([found, str(e["prior"])], capture_output=True,
                                       text=True, timeout=60)
                        notes.append("plasma %s restaurado a %r" % (e["tool"], e["prior"]))
                    else:
                        notes.append("plasma %s: herramienta ausente, no restaurado" % e["tool"])
                else:
                    notes.append("plasma %s: sin valor previo registrado; no restaurado (aplica el tema que quieras en Ajustes)" % e["tool"])
            elif t == "mkdir":
                if not e.get("existed"):
                    notes.append("mkdir %s: se deja el directorio (puede tener contenido del usuario)" % e["path"])
        except Exception as exc:  # noqa: BLE001
            notes.append("ERROR en %s: %s" % (t, exc))
    # 2) borrar creados que queden (pwa_gen y similares)
    for c in manifest.get("created", []):
        p = Path(c)
        if p.is_file() and "entries" not in c:
            # write_file/run_helper ya tratados arriba; esto cubre pwa_gen
            if p.name.endswith(".desktop") or "/icons/" in str(p):
                p.unlink(missing_ok=True)
                notes.append("borrado (creado por la acción) %s" % p)
    # Marcar consumido: el proximo undo --last toma el snapshot anterior.
    try:
        (snap / "UNDONE").write_text(
            datetime.now().isoformat(timespec="seconds") + "\n", encoding="utf-8")
    except OSError:
        pass
    return {"ok": True, "snapshot": str(snap), "notes": notes}


def _is_ops_snapshot(d: Path) -> bool:
    if (d / "UNDONE").exists():
        return False  # ya deshecho: undo --last debe avanzar (bug boot2)
    m = d / "manifest.json"
    if not m.is_file():
        return False
    try:
        return "entries" in json.loads(m.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False


def last_snapshot(home: Path):
    root = home / SNAP_ROOT
    if not root.is_dir():
        return None
    # Solo snapshots de ops (manifest con "entries"): el importador de
    # packs tambien deja snapshots/pack-<ts>/ en esta carpeta (con su
    # propio manifest.json de registro); sin este filtro undo --last
    # apuntaria ahi y fallaria (bug real guest boot1).
    def _snap_key(d):
        # Primario: mtime real del directorio. Dos snapshots en el mismo
        # ms tienen slugs distintos y el orden por nombre invertiria el
        # orden de creacion; el mtime conserva la secuencia de applies.
        try:
            return (d.stat().st_mtime, d.name)
        except OSError:
            return (0.0, d.name)
    snaps = sorted([d for d in root.iterdir()
                    if d.is_dir() and _is_ops_snapshot(d)],
                   key=_snap_key)
    return snaps[-1] if snaps else None


# ---------------------------------------------------------------- teach
TEACH_ROOTS = ("Descargas", "Downloads", "Documentos", "Documents",
               "Escritorio", "Desktop",
               ".local/share/sofia/apps", ".local/share/sofia/icons",
               ".config/sofia")
TEACH_MAX_FILES = 5000
TEACH_MAX_HASH_BYTES = 16 * 1024 * 1024


def _scan_index(home: Path) -> dict:
    files = {}
    dirs = set()
    capped = False
    for root_rel in TEACH_ROOTS:
        root = home / root_rel
        if not root.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames.sort()
            rel_dir = os.path.relpath(dirpath, home)
            if rel_dir != ".":
                dirs.add(rel_dir.replace(os.sep, "/"))
            for fn in sorted(filenames):
                if len(files) >= TEACH_MAX_FILES:
                    capped = True
                    continue
                p = Path(dirpath) / fn
                try:
                    st = p.lstat()
                except OSError:
                    continue
                sha = None
                if st.st_size <= TEACH_MAX_HASH_BYTES:
                    try:
                        h = hashlib.sha256()
                        with open(p, "rb") as fh:
                            for chunk in iter(lambda: fh.read(1 << 16), b""):
                                h.update(chunk)
                        sha = h.hexdigest()
                    except OSError:
                        sha = None
                rel = os.path.relpath(str(p), home).replace(os.sep, "/")
                files[rel] = {"sha256": sha, "size": st.st_size,
                              "inode": "%s:%s" % (st.st_dev, st.st_ino)}
    return {"files": files, "dirs": sorted(dirs), "capped": capped}


def teach_start(home: Path, label: str = "") -> dict:
    from collections import Counter  # noqa: F401 (used in generalize)
    scan = _scan_index(home)
    ts = datetime.now().strftime("%Y%m%d-%H%M%S")
    teach_dir = home / ".local/share/sofia/teach" / ("%s-%s" % (ts, slugify(label or "tarea")))
    teach_dir.mkdir(parents=True, exist_ok=True)
    baseline = {"created_at": datetime.now().isoformat(timespec="seconds"),
                "label": label, "roots": list(TEACH_ROOTS),
                "files": scan["files"], "dirs": scan["dirs"],
                "capped": scan["capped"]}
    (teach_dir / "baseline.json").write_text(
        json.dumps(baseline, indent=1, ensure_ascii=False), encoding="utf-8")
    return {"ok": True, "teach_dir": str(teach_dir),
            "files": len(scan["files"]), "dirs": len(scan["dirs"]),
            "capped": scan["capped"]}


def _diff_index(base: dict, cur: dict) -> dict:
    bf, cf = base["files"], cur["files"]
    created = {r: cf[r] for r in cf if r not in bf}
    deleted = {r: bf[r] for r in bf if r not in cf}
    modified = [r for r in cf if r in bf and
                ((cf[r]["sha256"] and bf[r]["sha256"] and cf[r]["sha256"] != bf[r]["sha256"])
                 or cf[r]["size"] != bf[r]["size"])]
    moves = []
    used_created = set()
    for drel in sorted(deleted):
        d = deleted[drel]
        match = None
        for crel in sorted(created):
            if crel in used_created:
                continue
            c = created[crel]
            if c["inode"] == d["inode"] or (d["sha256"] and c["sha256"] == d["sha256"]
                                            and c["size"] == d["size"]):
                match = crel
                break
        if match:
            used_created.add(match)
            moves.append((drel, match))
    moved_from = {m[0] for m in moves}
    created = {r: v for r, v in created.items() if r not in used_created}
    deleted = {r: v for r, v in deleted.items() if r not in moved_from}
    return {"created": created, "deleted": deleted, "modified": sorted(modified),
            "moves": moves,
            "created_dirs": sorted(set(cur["dirs"]) - set(base["dirs"])),
            "deleted_dirs": sorted(set(base["dirs"]) - set(cur["dirs"]))}


def _dominant_color(p: Path) -> str:
    try:
        from PIL import Image  # type: ignore
        im = Image.open(p).convert("RGB")
        im.thumbnail((16, 16))
        px = list(im.getdata())
        if not px:
            return "#388CF8"
        avg = tuple(sum(c[i] for c in px) // len(px) for i in range(3))
        return "#%02X%02X%02X" % avg
    except Exception:
        return "#388CF8"


def _generalize(diff: dict, home: Path):
    from collections import Counter
    # Contexto: padre mas comun de los origenes movidos; si no, raiz mas tocada.
    if diff["moves"]:
        parents = [r.rsplit("/", 1)[0] if "/" in r else "." for r, _ in diff["moves"]]
        ctx = Counter(parents).most_common()[0][0]
        if ctx == ".":
            ctx = diff["moves"][0][0].split("/")[0]
    else:
        touched = (list(diff["created"]) + list(diff["deleted"]) + diff["modified"]
                   + diff["created_dirs"])
        firsts = [r.split("/")[0] for r in touched]
        ctx = Counter(firsts).most_common()[0][0] if firsts else "Documentos"

    def gen(rel: str) -> str:
        if rel == ctx:
            return "{{CARPETA}}"
        if rel.startswith(ctx + "/"):
            return "{{CARPETA}}" + rel[len(ctx):]
        return "{{HOME}}/" + rel

    def gen_value(v: str) -> str:
        home_n = str(home).replace("\\", "/").rstrip("/")
        v_n = v.replace("\\", "/")
        if v_n.startswith(home_n + "/"):
            return gen(v_n[len(home_n) + 1:])
        if v_n == home_n:
            return "{{HOME}}"
        return v

    ops = []
    skipped = []
    for d in sorted(diff["created_dirs"], key=lambda r: (r.count("/"), r)):
        ops.append({"op": "mkdir", "path": gen(d)})
    # Moves del mismo padre/ext → un move glob (*.pdf), para que imitar
    # en otra carpeta mueva los archivos analogos, no los mismos nombres.
    from collections import defaultdict
    groups = defaultdict(list)
    singles = []
    for src, dst in sorted(diff["moves"]):
        sp = src.rsplit("/", 1)[0] if "/" in src else "."
        dp = dst.rsplit("/", 1)[0] if "/" in dst else "."
        sext = pathlib.Path(src).suffix
        sname = pathlib.Path(src).name
        groups[(sp, dp, sext)].append((src, dst))
        _ = sname
    grouped_src = set()
    for (sp, dp, sext), items in sorted(groups.items()):
        if len(items) >= 2:
            pat = "*" + sext if sext else "*"
            ops.append({"op": "move_file",
                        "from": gen(sp + "/" + pat) if sp != "." else gen(pat),
                        "to": gen(dp + "/" + pat) if dp != "." else gen(pat)})
            grouped_src.update(s for s, _ in items)
    for src, dst in sorted(diff["moves"]):
        if src not in grouped_src:
            singles.append((src, dst))
    for src, dst in sorted(singles):
        ops.append({"op": "move_file", "from": gen(src), "to": gen(dst)})
    # Iconos PNG creados bajo icons/ -> make_icon muestreando el color medio.
    icon_created = set()
    for rel in sorted(diff["created"]):
        if rel.startswith(".local/share/sofia/icons/") and rel.lower().endswith(".png"):
            color = _dominant_color(home / rel)
            letter = next((c.upper() for c in pathlib.Path(rel).stem if c.isalnum()), "S")
            ops.append({"op": "run_helper", "name": "make_icon",
                        "args": {"dest": gen(rel), "color": color, "letter": letter}})
            icon_created.add(rel)
    # .directory (creado o modificado) -> kwriteconfig de sus claves visibles.
    dir_handled = set()
    for rel in sorted(set(diff["created"]) | set(diff["modified"])):
        if pathlib.Path(rel).name != ".directory":
            continue
        p = home / rel
        made = False
        for key in ("Icon", "Name"):
            val = ini_read(p, "Desktop Entry", key)
            if val:
                ops.append({"op": "kwriteconfig", "file": gen(rel),
                            "group": "Desktop Entry", "key": key,
                            "value": gen_value(val)})
                made = True
        if made:
            dir_handled.add(rel)
    # Resto de creados/modificados de texto -> write_file con el contenido nuevo.
    for rel in sorted(set(diff["created"]) | set(diff["modified"])):
        if rel in icon_created or rel in dir_handled:
            continue
        p = home / rel
        try:
            raw = p.read_bytes()
        except OSError:
            skipped.append("no legible: %s" % rel)
            continue
        if len(raw) > MAX_WRITE_BYTES:
            skipped.append("binario/grande omitido (>32KB): %s" % rel)
            continue
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            skipped.append("binario omitido: %s" % rel)
            continue
        ops.append({"op": "write_file", "path": gen(rel), "content": text})
    for rel in sorted(diff["deleted"]):
        ops.append({"op": "delete_file", "path": gen(rel)})
    return ctx, ops, skipped


def _skill_text(display: str, slug: str, ctx: str, ops: list, skipped: list, when: str) -> str:
    sid = "ensenada-" + slug
    desc = ("Tarea enseñada por el usuario e imitable en SofIA: %s. "
            "Contexto original {{HOME}}/%s; al imitar se sustituye por la carpeta elegida."
            % (display, ctx))
    lines = [
        "---",
        "name: " + sid,
        "description: " + desc.replace("\n", " ")[:300],
        "---",
        "",
        "# Habilidad enseñada: " + display,
        "",
        "Demostrada por el usuario el %s. Los pasos exactos viven en receta.json"
        " junto a esta skill, con placeholders {{CARPETA}} (la carpeta donde se"
        " imita) y {{HOME}}." % when,
        "",
        "Pasos:",
    ]
    for ln in diff_text(ops).splitlines():
        lines.append("- " + ln)
    if skipped:
        lines.append("")
        lines.append("Omitido al generalizar (revisalo a mano si importa):")
        for s in skipped:
            lines.append("- " + s)
    lines += [
        "",
        "Para imitarla: en SofIA, accion Imite esta habilidad sobre la carpeta"
        " elegida. El circuito es siempre validar -> diff -> confirmar ->"
        " snapshot -> aplicar -> deshacer. Nunca se aplica sola.",
        "Nunca uses shell ni escribas archivos directo: devuelve ops JSON.",
    ]
    return "\n".join(lines) + "\n"


def _save_skill(home: Path, preview: dict) -> str:
    dest = home / ".config/opencode/skills" / preview["skill_id"]
    dest.mkdir(parents=True, exist_ok=True)
    (dest / "SKILL.md").write_text(preview["skill_text"], encoding="utf-8")
    (dest / "receta.json").write_text(
        json.dumps(preview["receta"], indent=2, ensure_ascii=False), encoding="utf-8")
    return str(dest)


def teach_stop(home: Path, teach_dir: Path, name: str = "", save: bool = False) -> dict:
    bpath = teach_dir / "baseline.json"
    if not bpath.is_file():
        return {"ok": False, "error": "sin baseline.json en %s (empezá con teach-start)" % teach_dir}
    base = json.loads(bpath.read_text(encoding="utf-8"))
    cur = _scan_index(home)
    diff = _diff_index(base, cur)
    ctx, ops, skipped = _generalize(diff, home)
    display = (name or "").strip() or ("tarea en " + ctx)
    slug = slugify(display)
    when = datetime.now().isoformat(timespec="seconds")
    receta = {"name": slug, "display_name": display, "context_rel": ctx,
              "ops": ops, "skipped": skipped, "teach_dir": str(teach_dir),
              "created_at": when, "generator": "sofia_ops teach (determinista, sin agente)"}
    preview = {"ok": True, "slug": slug, "skill_id": "ensenada-" + slug,
               "display_name": display, "context_rel": ctx, "ops": ops,
               "receta": receta, "skipped": skipped,
               "skill_text": _skill_text(display, slug, ctx, ops, skipped, when),
               "diff_summary": {
                   "created": sorted(diff["created"]), "deleted": sorted(diff["deleted"]),
                   "modified": diff["modified"],
                   "moves": [[a, b] for a, b in diff["moves"]],
                   "created_dirs": diff["created_dirs"]},
               "teach_dir": str(teach_dir)}
    (teach_dir / "pending.json").write_text(
        json.dumps(preview, indent=1, ensure_ascii=False), encoding="utf-8")
    if save:
        preview["saved"] = True
        preview["skill_dir"] = _save_skill(home, preview)
    else:
        preview["saved"] = False
    return preview


def teach_save(home: Path, teach_dir: Path) -> dict:
    ppath = teach_dir / "pending.json"
    if not ppath.is_file():
        return {"ok": False, "error": "sin pending.json en %s (primero Terminar)" % teach_dir}
    preview = json.loads(ppath.read_text(encoding="utf-8"))
    dest = _save_skill(home, preview)
    return {"ok": True, "skill_id": preview["skill_id"], "skill_dir": dest}


def teach_list_skills(home: Path) -> dict:
    root = home / ".config/opencode/skills"
    out = []
    if root.is_dir():
        for d in sorted(root.iterdir()):
            rec = d / "receta.json"
            if d.is_dir() and d.name.startswith("ensenada-") and rec.is_file():
                try:
                    r = json.loads(rec.read_text(encoding="utf-8"))
                except ValueError:
                    r = {}
                out.append({"skill_id": d.name, "name": r.get("display_name", d.name),
                            "context_rel": r.get("context_rel", "")})
    return {"ok": True, "skills": out}


def _substitute(obj, home: Path, carpeta: Path):
    if isinstance(obj, str):
        return obj.replace("{{HOME}}", str(home)).replace("{{CARPETA}}", str(carpeta))
    if isinstance(obj, list):
        return [_substitute(v, home, carpeta) for v in obj]
    if isinstance(obj, dict):
        return {k: _substitute(v, home, carpeta) for k, v in obj.items()}
    return obj


def imitate_skill(home: Path, skill: str, carpeta: str, apply: bool = False) -> dict:
    cands = [home / ".config/opencode/skills" / skill,
             home / ".config/opencode/skills" / ("ensenada-" + skill.removeprefix("ensenada-"))]
    rec_path = None
    for c in cands:
        if (c / "receta.json").is_file():
            rec_path = c / "receta.json"
            skill_id = c.name
            break
    if rec_path is None:
        p = Path(skill).expanduser()
        if (p / "receta.json").is_file():
            rec_path = p / "receta.json"
            skill_id = p.name
        else:
            return {"ok": False, "error": "habilidad no encontrada: %s" % skill}
    try:
        receta = json.loads(rec_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return {"ok": False, "error": "receta.json ilegible: %s" % exc}
    try:
        target = resolve_under_home(carpeta, home)
    except ValueError as exc:
        return {"ok": False, "error": str(exc)}
    ops_inst = _substitute(receta.get("ops", []), home, target)
    v = validate_proposal({"ops": ops_inst}, home)
    if not v["ok"]:
        return {"ok": False, "skill_id": skill_id, "errors": v["errors"],
                "ops": ops_inst}
    out = {"ok": True, "skill_id": skill_id, "carpeta": str(target),
           "ops": v["ops"], "diff": diff_text(v["ops"])}
    if apply:
        r = apply_ops(v["ops"], home)
        out.update(r)
        out["applied"] = r.get("ok", False)
    return out


# ---------------------------------------------------------------- CLI
def load_proposal(src: str, home: Path) -> dict:
    if src == "-":
        text = sys.stdin.read()
    else:
        text = Path(src).read_text(encoding="utf-8")
    return json.loads(text)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="sofia_ops.py", description="SofIA · motor de operaciones")
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("validate", "apply"):
        s = sub.add_parser(name)
        s.add_argument("source", help="proposal.json o - (stdin)")
    u = sub.add_parser("undo")
    u.add_argument("source", nargs="?", help="directorio snapshot")
    u.add_argument("--last", action="store_true", help="último snapshot")
    sub.add_parser("snapshots")
    ts = sub.add_parser("teach-start")
    ts.add_argument("--label", default="")
    tsp = sub.add_parser("teach-stop")
    tsp.add_argument("dir")
    tsp.add_argument("--name", default="")
    tsp.add_argument("--save", action="store_true")
    tsv = sub.add_parser("teach-save")
    tsv.add_argument("dir")
    sub.add_parser("teach-list")
    im = sub.add_parser("imitate")
    im.add_argument("skill")
    im.add_argument("carpeta")
    im.add_argument("--apply", action="store_true")
    args = ap.parse_args(argv)
    home = home_dir()
    try:
        if args.cmd == "validate":
            data = load_proposal(args.source, home)
            v = validate_proposal(data, home)
            v_out = {"ok": v["ok"], "errors": v["errors"],
                     "ops": v["ops"], "diff": diff_text(v["ops"]) if v["ok"] else ""}
            print(json.dumps(v_out, ensure_ascii=False, indent=2))
            return 0 if v["ok"] else 2
        if args.cmd == "apply":
            data = load_proposal(args.source, home)
            v = validate_proposal(data, home)
            if not v["ok"]:
                print(json.dumps({"ok": False, "errors": v["errors"]}, ensure_ascii=False))
                return 2
            r = apply_ops(v["ops"], home)
            print(json.dumps(r, ensure_ascii=False, indent=2))
            return 0 if r["ok"] else 1
        if args.cmd == "undo":
            snap = None
            if args.last or not args.source:
                snap = last_snapshot(home)
            else:
                snap = Path(args.source).expanduser()
                if not snap.is_absolute():
                    snap = home / snap
            if snap is None or not snap.is_dir():
                print(json.dumps({"ok": False, "error": "no hay snapshot para deshacer"},
                                 ensure_ascii=False))
                return 2
            r = undo_snapshot(snap, home)
            print(json.dumps(r, ensure_ascii=False, indent=2))
            return 0 if r["ok"] else 1
        if args.cmd == "teach-start":
            print(json.dumps(teach_start(home, args.label), ensure_ascii=False, indent=2))
            return 0
        if args.cmd == "teach-stop":
            td = Path(args.dir).expanduser()
            if not td.is_absolute():
                td = home / td
            r = teach_stop(home, td, args.name, args.save)
            print(json.dumps(r, ensure_ascii=False, indent=2))
            return 0 if r.get("ok") else 2
        if args.cmd == "teach-save":
            td = Path(args.dir).expanduser()
            if not td.is_absolute():
                td = home / td
            r = teach_save(home, td)
            print(json.dumps(r, ensure_ascii=False, indent=2))
            return 0 if r.get("ok") else 2
        if args.cmd == "teach-list":
            print(json.dumps(teach_list_skills(home), ensure_ascii=False, indent=2))
            return 0
        if args.cmd == "imitate":
            r = imitate_skill(home, args.skill, args.carpeta, args.apply)
            print(json.dumps(r, ensure_ascii=False, indent=2))
            return 0 if r.get("ok") else 2
        if args.cmd == "snapshots":
            root = home / SNAP_ROOT
            items = []
            if root.is_dir():
                for d in sorted(root.iterdir(), key=lambda x: x.stat().st_mtime):
                    if d.is_dir() and _is_ops_snapshot(d):
                        items.append({"snapshot": str(d), "name": d.name})
            print(json.dumps({"ok": True, "snapshots": items,
                              "last": items[-1]["snapshot"] if items else None},
                             ensure_ascii=False, indent=2))
            return 0
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
