#!/usr/bin/env python3
"""SofIA theme packs: validate / list / apply / import / export / create.

A theme is DATA only (manifest.json + optional wallpaper + optional
sanitized SVG icon overrides). No executable code ever ships in a
pack. This helper mirrors the strictness of sofia_ops.py: schema is
validated before anything is installed or applied, snapshots are
taken before shell.json is touched, and zip imports are checked
against zip-slip (absolute paths, ".." components, symlink entries)
plus a file allowlist and size caps.

CLI (JSON out, like the other bridge helpers):
  list
  validate <dir|zip>
  apply <id>                      (snapshot + writes shell.json theme/accent)
  derive-accent <image>
  create --from-prompt "<text>"   (deterministic keyword themes for the IA path)
  export <id> <zip>
  import <zip>                    (validates, installs under the user themes dir)

Paths can be overridden for tests via SOFIA_THEME_BUILTIN_DIR,
SOFIA_THEME_USER_DIR and SOFIA_SHELL_PREF.
"""
import hashlib
import json
import os
import re
import shutil
import sys
import time
import zipfile
from pathlib import Path

BUILTIN_DIR = Path(os.environ.get("SOFIA_THEME_BUILTIN_DIR",
                                   "/usr/share/sofia/themes"))
USER_DIR = Path(os.environ.get(
    "SOFIA_THEME_USER_DIR",
    str(Path.home() / ".local" / "share" / "sofia" / "themes")))
PREF_PATH = Path(os.environ.get(
    "SOFIA_SHELL_PREF",
    str(Path.home() / ".config" / "sofia" / "shell.json")))

SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
HEX_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")
ICON_SHAPES = ("squircle", "circle", "square")
DOCK_STYLES = ("glass", "solid", "floating")
WALLPAPER_EXTS = (".jpg", ".jpeg", ".png")
MAX_WALLPAPER = 8 * 1024 * 1024
MAX_PACK = 25 * 1024 * 1024
MAX_ICONS = 64


def out(obj):
    print(json.dumps(obj, ensure_ascii=False, separators=(",", ":")))


def fail(msg, **extra):
    o = {"ok": False, "error": msg}
    o.update(extra)
    out(o)
    return 1


def _is_hex(v):
    return isinstance(v, str) and bool(HEX_RE.match(v))


def validate_manifest(m, where="manifest.json"):
    """Return list of errors (empty = valid)."""
    errs = []
    if not isinstance(m, dict):
        return ["%s: no es un objeto JSON" % where]
    tid = m.get("id")
    if not isinstance(tid, str) or not SLUG_RE.match(tid or ""):
        errs.append("id: debe ser un slug [a-z0-9-]")
    for k in ("name_es", "author", "version"):
        if not isinstance(m.get(k), str) or not m.get(k).strip():
            errs.append("%s: falta o no es texto" % k)
    if "description_es" in m and not isinstance(m["description_es"], str):
        errs.append("description_es: debe ser texto")
    wp = m.get("wallpaper", None)
    if wp is not None:
        if not isinstance(wp, str) or wp.startswith("/") or ".." in Path(wp).parts:
            errs.append("wallpaper: ruta fuera del pack")
        elif Path(wp).suffix.lower() not in WALLPAPER_EXTS:
            errs.append("wallpaper: extension no permitida (jpg/jpeg/png)")
        elif wp != "wallpaper" + Path(wp).suffix.lower():
            errs.append("wallpaper: debe llamarse wallpaper.<ext> en la raiz del pack")
    acc = m.get("accentSeed", None)
    if acc is not None and not _is_hex(acc):
        errs.append("accentSeed: debe ser #RRGGBB o null")
    if m.get("iconShape") not in ICON_SHAPES:
        errs.append("iconShape: debe ser uno de %s" % ",".join(ICON_SHAPES))
    tint = m.get("iconTint", None)
    if tint is not None and not _is_hex(tint):
        errs.append("iconTint: debe ser #RRGGBB o null")
    if m.get("dockStyle") not in DOCK_STYLES:
        errs.append("dockStyle: debe ser uno de %s" % ",".join(DOCK_STYLES))
    wo = m.get("widgetOpacity")
    if not isinstance(wo, (int, float)) or isinstance(wo, bool) or not (0 <= wo <= 1):
        errs.append("widgetOpacity: debe ser numero 0..1")
    stops = m.get("shelfStops")
    if (not isinstance(stops, list) or len(stops) != 3
            or not all(_is_hex(s) for s in stops)):
        errs.append("shelfStops: deben ser 3 colores #RRGGBB")
    rs = m.get("radiusScale")
    if not isinstance(rs, (int, float)) or isinstance(rs, bool) or not (0.8 <= rs <= 1.2):
        errs.append("radiusScale: debe ser numero 0.8..1.2")
    fs = m.get("fontScale", 1)
    if not isinstance(fs, (int, float)) or isinstance(fs, bool) or not (0.9 <= fs <= 1.15):
        errs.append("fontScale: debe ser numero 0.9..1.15")
    return errs


def read_manifest(d):
    p = Path(d) / "manifest.json"
    return json.loads(p.read_text(encoding="utf-8"))


def check_pack_files(d, manifest):
    """Allowlist + sizes for an unpacked pack dir. Returns errors."""
    errs = []
    d = Path(d)
    wp = manifest.get("wallpaper")
    total = 0
    icons = 0
    for p in sorted(d.rglob("*")):
        if p.is_dir():
            continue
        rel = p.relative_to(d).as_posix()
        total += p.stat().st_size
        if rel == "manifest.json":
            continue
        if wp and rel == wp:
            if p.stat().st_size > MAX_WALLPAPER:
                errs.append("wallpaper supera 8 MB")
            continue
        if rel.startswith("icons/") and p.suffix.lower() == ".svg":
            icons += 1
            txt = p.read_text(encoding="utf-8", errors="ignore")
            if "<script" in txt.lower() or "javascript:" in txt.lower():
                errs.append("icons/%s: SVG con script, rechazado" % p.name)
            continue
        errs.append("archivo no permitido en el pack: %s" % rel)
    if total > MAX_PACK:
        errs.append("pack supera 25 MB")
    if icons > MAX_ICONS:
        errs.append("demasiados iconos (>64)")
    if wp and not (d / wp).is_file():
        errs.append("wallpaper declarado pero ausente: %s" % wp)
    return errs


def find_theme(tid):
    for base in (USER_DIR, BUILTIN_DIR):
        d = base / tid
        if (d / "manifest.json").is_file():
            return d
    return None


def list_themes():
    # Precedence: a user pack shadows a builtin with the same id
    # (mirrors the C++ collectThemeDirs); output order stays
    # builtin-first, then user themes by id.
    by_id = {}
    for base, builtin in ((BUILTIN_DIR, True), (USER_DIR, False)):
        if not base.is_dir():
            continue
        for d in sorted(p for p in base.iterdir() if p.is_dir()):
            mf = d / "manifest.json"
            if not mf.is_file():
                continue
            try:
                m = json.loads(mf.read_text(encoding="utf-8"))
            except Exception:
                continue
            tid = m.get("id")
            if not isinstance(tid, str):
                continue
            if validate_manifest(m):
                continue
            by_id[tid] = (m, d, builtin)
    items = []
    for tid in sorted(by_id, key=lambda t: (not by_id[t][2], t)):
        m, d, builtin = by_id[tid]
        if True:
            wp = m.get("wallpaper")
            items.append({
                "id": tid,
                "name_es": m.get("name_es", tid),
                "author": m.get("author", ""),
                "version": m.get("version", ""),
                "description_es": m.get("description_es", ""),
                "accentSeed": m.get("accentSeed"),
                "iconShape": m.get("iconShape"),
                "iconTint": m.get("iconTint"),
                "dockStyle": m.get("dockStyle"),
                "widgetOpacity": m.get("widgetOpacity"),
                "shelfStops": m.get("shelfStops"),
                "radiusScale": m.get("radiusScale", 1),
                "fontScale": m.get("fontScale", 1),
                "wallpaper": str(d / wp) if wp else "",
                "builtin": builtin,
            })
    return items


def derive_accent(img_path):
    """Dominant saturated colour of a 64x64 downscale. None if unreadable."""
    try:
        from PIL import Image
    except Exception:
        return None
    try:
        im = Image.open(img_path).convert("RGB")
    except Exception:
        return None
    im = im.resize((64, 64))
    best = None
    best_score = -1
    counts = {}
    for r, g, b in im.getdata():
        mx, mn = max(r, g, b), min(r, g, b)
        sat = mx - mn
        if sat < 40 or mx < 40:
            continue
        key = (r // 32 * 32, g // 32 * 32, b // 32 * 32)
        counts[key] = counts.get(key, 0) + 1
        score = counts[key] * (1 + sat / 64.0)
        if score > best_score:
            best_score = score
            best = key
    if best is None:
        return None
    return "#%02X%02X%02X" % best


def snapshot_pref():
    if PREF_PATH.is_file():
        PREF_PATH.parent.mkdir(parents=True, exist_ok=True)
        snap = PREF_PATH.with_name(
            "shell.json.bak-%d" % int(time.time()))
        shutil.copyfile(PREF_PATH, snap)
        return str(snap)
    return ""


def read_pref():
    try:
        o = json.loads(PREF_PATH.read_text(encoding="utf-8"))
        return o if isinstance(o, dict) else {}
    except Exception:
        return {}


def write_pref(o):
    PREF_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = PREF_PATH.with_name(PREF_PATH.name + ".tmp")
    tmp.write_text(json.dumps(o, ensure_ascii=False,
                              separators=(",", ":")), encoding="utf-8")
    tmp.replace(PREF_PATH)


def cmd_list(_a):
    out({"ok": True, "themes": list_themes()})
    return 0


def cmd_validate(a):
    if not a:
        return fail("uso: validate <dir|zip>")
    target = Path(a[0])
    if target.is_dir():
        try:
            m = read_manifest(target)
        except Exception as e:
            return fail("manifest.json ilegible: %s" % e)
        errs = validate_manifest(m) + check_pack_files(target, m)
        if errs:
            return fail("Tema invalido.", errors=errs)
        out({"ok": True, "id": m["id"], "name_es": m["name_es"],
             "author": m["author"]})
        return 0
    if target.is_file() and zipfile.is_zipfile(target):
        res, errs = inspect_zip(target)
        if errs:
            return fail("Tema invalido.", errors=errs)
        out({"ok": True, "id": res["manifest"]["id"],
             "name_es": res["manifest"]["name_es"],
             "author": res["manifest"]["author"]})
        return 0
    return fail("no existe la carpeta ni el zip: %s" % target)


def zip_entries(z, errs):
    """Yield (ZipInfo, clean_rel); safety violations go to `errs`."""
    for info in z.infolist():
        name = info.filename
        if name.startswith("/") or "\\" in name:
            errs.append("entrada absoluta o con barra invertida: %s" % name)
            continue
        parts = Path(name).parts
        if ".." in parts:
            errs.append("entrada zip-slip (..): %s" % name)
            continue
        is_symlink = (info.external_attr >> 16) & 0o170000 == 0o120000
        if is_symlink:
            errs.append("entrada symlink rechazada: %s" % name)
            continue
        yield info, name


def inspect_zip(zpath):
    """Validate a theme zip without extracting. Returns (info, errors)."""
    errs = []
    try:
        z = zipfile.ZipFile(zpath)
    except Exception as e:
        return None, ["zip ilegible: %s" % e]
    names = []
    total = 0
    for info, name in zip_entries(z, errs):
        if info.is_dir():
            continue
        names.append(name)
        total += info.file_size
    if errs:
        return None, errs
    if total > MAX_PACK:
        errs.append("pack supera 25 MB")
    # Locate manifest at root or under a single <id>/ prefix.
    prefix = ""
    if "manifest.json" not in names:
        cands = sorted({n.split("/")[0] for n in names
                        if n.endswith("/manifest.json")})
        if len(cands) == 1:
            prefix = cands[0] + "/"
        else:
            errs.append("falta manifest.json en la raiz del zip")
            return None, errs
    try:
        m = json.loads(z.read(prefix + "manifest.json").decode("utf-8"))
    except Exception as e:
        return None, ["manifest.json ilegible: %s" % e]
    errs += validate_manifest(m)
    wp = m.get("wallpaper")
    icons = 0
    for name in names:
        rel = name[len(prefix):] if name.startswith(prefix) else name
        if rel == "manifest.json":
            continue
        if wp and rel == wp:
            if z.getinfo(name).file_size > MAX_WALLPAPER:
                errs.append("wallpaper supera 8 MB")
            continue
        if rel.startswith("icons/") and rel.lower().endswith(".svg"):
            icons += 1
            txt = z.read(name).decode("utf-8", errors="ignore").lower()
            if "<script" in txt or "javascript:" in txt:
                errs.append("icons: SVG con script, rechazado: %s" % rel)
            continue
        errs.append("archivo no permitido en el pack: %s" % rel)
    if wp and (prefix + wp) not in names:
        errs.append("wallpaper declarado pero ausente: %s" % wp)
    if icons > MAX_ICONS:
        errs.append("demasiados iconos (>64)")
    if errs:
        return None, errs
    return {"manifest": m, "prefix": prefix}, []


def cmd_import(a):
    if not a:
        return fail("uso: import <zip>")
    zpath = Path(a[0])
    if not zpath.is_file():
        return fail("no existe el zip: %s" % zpath)
    info, errs = inspect_zip(zpath)
    if errs:
        return fail("Importacion rechazada. Nada fue instalado.", errors=errs)
    m = info["manifest"]
    tid = m["id"]
    dest = USER_DIR / tid
    if dest.exists():
        return fail("ya existe un tema con id %r en la carpeta del usuario" % tid)
    staging = USER_DIR / (".import-" + tid)
    if staging.exists():
        shutil.rmtree(staging)
    staging.mkdir(parents=True)
    try:
        with zipfile.ZipFile(zpath) as z:
            safety = []
            for zi, name in zip_entries(z, safety):
                if zi.is_dir():
                    continue
                rel = name[len(info["prefix"]):] \
                    if name.startswith(info["prefix"]) else name
                target = staging / rel
                if not str(target.resolve()).startswith(
                        str(staging.resolve()) + "/"):
                    return fail("zip-slip detectado; nada fue instalado")
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(z.read(name))
            if safety:
                shutil.rmtree(staging, ignore_errors=True)
                return fail("Importacion rechazada. Nada fue instalado.",
                            errors=safety)
        errs = validate_manifest(read_manifest(staging)) \
            + check_pack_files(staging, read_manifest(staging))
        if errs:
            shutil.rmtree(staging, ignore_errors=True)
            return fail("Importacion rechazada. Nada fue instalado.",
                        errors=errs)
        staging.replace(dest)
    except Exception as e:
        shutil.rmtree(staging, ignore_errors=True)
        return fail("importacion fallida: %s" % e)
    out({"ok": True, "id": tid, "path": str(dest),
         "name_es": m["name_es"], "author": m["author"]})
    return 0


def cmd_export(a):
    if len(a) < 2:
        return fail("uso: export <id> <zip>")
    d = find_theme(a[0])
    if d is None:
        return fail("tema no encontrado: %s" % a[0])
    dest = Path(a[1])
    dest.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as z:
        for p in sorted(d.rglob("*")):
            if p.is_file():
                z.write(p, p.relative_to(d).as_posix())
    out({"ok": True, "id": a[0], "zip": str(dest)})
    return 0


def cmd_apply(a):
    if not a:
        return fail("uso: apply <id>")
    tid = a[0]
    d = find_theme(tid)
    if d is None:
        return fail("tema no encontrado: %s" % tid)
    try:
        m = read_manifest(d)
    except Exception as e:
        return fail("manifest ilegible: %s" % e)
    errs = validate_manifest(m)
    if errs:
        return fail("tema invalido, nada fue aplicado", errors=errs)
    accent = m.get("accentSeed")
    wp = m.get("wallpaper")
    if wp:
        derived = derive_accent(d / wp)
        if derived:
            accent = derived
    snap = snapshot_pref()
    o = read_pref()
    o["theme"] = tid
    if accent:
        o["accent"] = accent
    write_pref(o)
    out({"ok": True, "id": tid, "accent": accent or "",
         "snapshot": snap, "applied": False, "preview": str(d)})
    return 0


def cmd_derive(a):
    if not a:
        return fail("uso: derive-accent <imagen>")
    acc = derive_accent(Path(a[0]))
    if not acc:
        return fail("no se pudo derivar el acento (imagen ilegible o sin color)")
    out({"ok": True, "accent": acc})
    return 0


# Deterministic keyword themes for the IA create-theme path. The agent
# proposes files via the existing ops flow (see sdk/recipe.md); this
# CLI is the same mapping, callable directly and used in tests.
CREATE_PRESETS = [
    (("oceano", "océano", "azul oscuro", "petroleo"),
     {"suffix": "oceano-oscuro", "name_es": "Océano oscuro creado",
      "accentSeed": "#1FB6D8", "iconShape": "circle", "dockStyle": "solid",
      "shelfStops": ["#1FB6D8", "#0B6FA4", "#14457E"],
      "widgetOpacity": 0.92, "radiusScale": 1.0}),
    (("bosque", "verde"),
     {"suffix": "bosque-creado", "name_es": "Bosque creado",
      "accentSeed": "#2DBE8A", "iconShape": "squircle", "dockStyle": "floating",
      "shelfStops": ["#2DBE8A", "#1FA97A", "#388CF8"],
      "widgetOpacity": 0.88, "radiusScale": 1.0}),
    (("noche", "estrell", "indigo", "índigo", "violeta"),
     {"suffix": "noche-creada", "name_es": "Noche creada",
      "accentSeed": "#9B7BFF", "iconShape": "square", "dockStyle": "glass",
      "shelfStops": ["#9B7BFF", "#5A4BD1", "#FF8FB0"],
      "widgetOpacity": 0.85, "radiusScale": 1.05}),
    (("caramelo", "rosa", "pastel"),
     {"suffix": "caramelo-creado", "name_es": "Caramelo creado",
      "accentSeed": "#FF6B9D", "iconShape": "circle", "dockStyle": "floating",
      "shelfStops": ["#FF8FB0", "#FF6B9D", "#FF8A3D"],
      "widgetOpacity": 0.9, "radiusScale": 1.1}),
    (("grafito", "minimal", "gris", "grises"),
     {"suffix": "grafito-creado", "name_es": "Grafito creado",
      "accentSeed": "#A8B3C7", "iconShape": "square", "dockStyle": "solid",
      "shelfStops": ["#A8B3C7", "#6B7686", "#3E4654"],
      "widgetOpacity": 1.0, "radiusScale": 0.95}),
]


def make_gradient_wallpaper(path, stops):
    from PIL import Image, ImageDraw
    w, h = 1280, 720
    img = Image.new("RGB", (w, h))
    dr = ImageDraw.Draw(img)
    cols = [tuple(int(s[i:i + 2], 16) for i in (1, 3, 5)) for s in stops]
    for y in range(h):
        t = y / float(h - 1)
        if t < 0.5:
            a, b, u = cols[0], cols[1], t * 2
        else:
            a, b, u = cols[1], cols[2], (t - 0.5) * 2
        dr.line([(0, y), (w, y)],
                fill=tuple(int(a[i] + (b[i] - a[i]) * u) for i in range(3)))
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(str(path), "JPEG", quality=82)


def cmd_create(a):
    prompt = ""
    if "--from-prompt" in a:
        i = a.index("--from-prompt")
        if i + 1 < len(a):
            prompt = a[i + 1]
    if not prompt.strip():
        return fail('uso: create --from-prompt "<texto>"')
    low = prompt.lower()
    preset = None
    for keys, p in CREATE_PRESETS:
        if any(k in low for k in keys):
            preset = dict(p)
            break
    if preset is None:
        h = hashlib.sha256(low.encode("utf-8")).hexdigest()[:6]
        preset = {"suffix": "tema-" + h, "name_es": "Tema creado",
                  "accentSeed": "#388CF8", "iconShape": "squircle",
                  "dockStyle": "glass",
                  "shelfStops": ["#388CF8", "#7A3FF2", "#FF5F9E"],
                  "widgetOpacity": 0.88, "radiusScale": 1.0}
    tid = preset.pop("suffix")
    n = 2
    base = tid
    while (USER_DIR / tid).exists():
        tid = "%s-%d" % (base, n)
        n += 1
    d = USER_DIR / tid
    d.mkdir(parents=True)
    manifest = {
        "id": tid,
        "name_es": preset["name_es"],
        "author": "Vos (con SofIA)",
        "version": "1.0",
        "description_es": "Creado desde el pedido: " + prompt.strip()[:80],
        "wallpaper": "wallpaper.jpg",
        "accentSeed": preset["accentSeed"],
        "iconShape": preset["iconShape"],
        "iconTint": None,
        "dockStyle": preset["dockStyle"],
        "widgetOpacity": preset["widgetOpacity"],
        "shelfStops": preset["shelfStops"],
        "radiusScale": preset["radiusScale"],
        "fontScale": 1.0,
    }
    (d / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8")
    try:
        make_gradient_wallpaper(d / "wallpaper.jpg", preset["shelfStops"])
    except Exception:
        manifest["wallpaper"] = None
        (d / "manifest.json").write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8")
    errs = validate_manifest(manifest) + check_pack_files(d, manifest)
    if errs:
        shutil.rmtree(d, ignore_errors=True)
        return fail("tema creado invalido, nada quedo guardado", errors=errs)
    out({"ok": True, "id": tid, "path": str(d), "applied": False,
         "note": "aparece en la galeria en vista previa; Aplicar lo fija"})
    return 0


COMMANDS = {
    "list": cmd_list,
    "validate": cmd_validate,
    "apply": cmd_apply,
    "derive-accent": cmd_derive,
    "create": cmd_create,
    "export": cmd_export,
    "import": cmd_import,
}


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if not argv or argv[0] not in COMMANDS:
        return fail("uso: sofia_theme.py {%s} ..." % "|".join(sorted(COMMANDS)))
    return COMMANDS[argv[0]](argv[1:])


if __name__ == "__main__":
    sys.exit(main())
