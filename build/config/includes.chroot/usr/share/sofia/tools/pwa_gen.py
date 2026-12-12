#!/usr/bin/env python3
"""Genesis · Generador de apps web (PWA) desde nombre + URL.

Crea un lanzador `.desktop` en el menú de aplicaciones del usuario
(por defecto `~/.local/share/applications`) que abre la URL con
Firefox ESR usando el perfil por defecto (sin flags de perfil: no
toca perfiles ajenos y la instancia única abre la ventana).

El icono es arte propio generado con PIL (gradiente + letra inicial,
sin logos de terceros); si PIL no está disponible se usa el icono del
tema `web-browser` en vez de fallar.

Uso:
    python3 pwa_gen.py "YouTube" https://www.youtube.com
    python3 pwa_gen.py "Mi Banco" https://example.com --out-dir ~/.local/share/applications

Composición con el inspector iOS: `ios_compat.py analyze` nunca
ejecuta la `.ipa`; si el servicio tiene versión web, se instala aquí
como app web con el generador (ver README de esta carpeta).

Seguridad de la URL (válida o rechazada, nunca "arreglada" en silencio):
- Solo `http`/`https` con host. Se rechazan otros esquemas (`file://`,
  `ftp://`...), espacios/controles y los caracteres comilla, apóstrofe,
  barra invertida, backtick, `<`, `>` y `%` (porque `%` es código de
  campo en el formato `.desktop`: una URL codificada al estilo `%20`
  debe venir decodificada).
- El resto de metacaracteres de shell que una URL legítima puede traer
  (`$`, `;`, `&`, `|`, paréntesis...) se neutralizan entrecomillando
  el argumento con `shlex.quote`, así el `Exec=` siempre se divide en
  exactamente dos argv: el navegador y la URL intacta.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import shlex
import sys
import unicodedata
from pathlib import Path
from urllib.parse import urlparse

REJECT_CHARS = set("\"'\\`<>%")
ICON_FONT_CANDIDATES = (
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf",
    "C:/Windows/Fonts/arialbd.ttf",
    "C:/Windows/Fonts/arial.ttf",
)


def slugify(name: str) -> str:
    """Nombre de archivo seguro: minúsculas ASCII y guiones, sin
    traversal (sin `/`, sin puntos, sin sorpresas)."""
    ascii_name = (
        unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode("ascii")
    )
    slug = re.sub(r"[^a-z0-9]+", "-", ascii_name.lower()).strip("-")[:40].rstrip("-")
    return slug or "app-web"


def validate_name(name: str) -> str:
    clean = name.strip()
    if not clean:
        raise ValueError("El nombre no puede estar vacío.")
    if len(clean) > 80:
        raise ValueError("El nombre es demasiado largo (máx. 80 caracteres).")
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in clean):
        raise ValueError("El nombre contiene caracteres de control (sin saltos de línea).")
    return clean


def validate_url(url: str) -> str:
    clean = url.strip()
    if not clean:
        raise ValueError("La URL no puede estar vacía.")
    bad = [ch for ch in clean if ch.isspace() or ord(ch) < 32 or ord(ch) == 127 or ch in REJECT_CHARS]
    if bad:
        raise ValueError(
            "URL no válida: contiene %r. Usa una URL http(s) decodificada, "
            "sin espacios ni comillas." % ("".join(sorted(set(bad))),)
        )
    parsed = urlparse(clean)
    if parsed.scheme not in ("http", "https") or not parsed.netloc or not parsed.hostname:
        raise ValueError(
            "URL no válida: %r (solo se aceptan URLs http/https con host)." % (clean,)
        )
    return clean


def validate_browser(browser: str) -> str:
    clean = browser.strip()
    if not re.fullmatch(r"[A-Za-z0-9_./-]+", clean):
        raise ValueError("Navegador no válido: %r (solo letras, números, '.', '/' y '-')." % (browser,))
    return clean


def make_icon(name: str, dest: Path) -> Path | None:
    """Icono propio 256x256: gradiente vertical determinista por
    nombre + letra inicial. Devuelve None si PIL no está disponible."""
    try:
        from PIL import Image, ImageDraw, ImageFont
    except ImportError:
        return None
    digest = hashlib.sha256(name.encode("utf-8")).digest()
    top = (digest[0], digest[1], digest[2])
    bottom = (digest[3], digest[4], digest[5])
    size = 256
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    grad = Image.new("RGB", (size, size))
    for y in range(size):
        t = y / float(size - 1)
        color = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        for x in range(size):
            grad.putpixel((x, y), color)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size, size], radius=int(size * 0.24), fill=255)
    img = Image.composite(grad.convert("RGBA"), img, mask)
    letter = next((ch.upper() for ch in name if ch.isalnum()), "W")
    font = None
    for candidate in ICON_FONT_CANDIDATES:
        if Path(candidate).exists():
            try:
                font = ImageFont.truetype(candidate, 140)
                break
            except Exception:
                continue
    if font is None:
        try:
            font = ImageFont.load_default(size=140)
        except TypeError:
            font = ImageFont.load_default()
    draw = ImageDraw.Draw(img)
    bbox = draw.textbbox((0, 0), letter, font=font)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    draw.text(((size - tw) // 2 - bbox[0], (size - th) // 2 - bbox[1]),
              letter, font=font, fill=(255, 255, 255, 255))
    dest.parent.mkdir(parents=True, exist_ok=True)
    img.save(dest, format="PNG")
    return dest


def make_entry(name: str, url: str, icon: str = "web-browser", browser: str = "firefox-esr") -> str:
    name = validate_name(name)
    url = validate_url(url)
    browser = validate_browser(browser)
    return (
        "[Desktop Entry]\n"
        "Type=Application\n"
        "Version=1.0\n"
        f"Name={name}\n"
        f"Exec={browser} {shlex.quote(url)}\n"
        f"Icon={icon}\n"
        "Categories=Network;WebBrowser;\n"
        "Terminal=false\n"
    )


def create_entry(name: str, url: str, out_dir: Path, browser: str = "firefox-esr") -> Path:
    """Escribe el .desktop (con sufijo -2, -3... si el slug ya existe:
    nunca sobrescribe en silencio) y devuelve su ruta."""
    name = validate_name(name)
    url = validate_url(url)
    browser = validate_browser(browser)
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    stem = f"genesis-{slugify(name)}"
    candidate = out_dir / f"{stem}.desktop"
    suffix = 2
    while candidate.exists():
        candidate = out_dir / f"{stem}-{suffix}.desktop"
        suffix += 1
    icon_path = make_icon(name, out_dir / "icons" / f"{candidate.stem}.png")
    icon_value = str(icon_path) if icon_path is not None else "web-browser"
    candidate.write_text(make_entry(name, url, icon=icon_value, browser=browser), encoding="utf-8")
    return candidate


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="pwa_gen.py",
        description="Genesis · Generador de apps web (PWA): nombre + URL -> acceso en el menú de aplicaciones.",
        epilog='Ejemplo: pwa_gen.py "YouTube" https://www.youtube.com',
    )
    parser.add_argument("name", help="Nombre visible de la app web (ej.: YouTube)")
    parser.add_argument("url", help="URL http(s) del servicio (ej.: https://www.youtube.com)")
    parser.add_argument(
        "--out-dir", type=Path, default=Path.home() / ".local/share/applications",
        help="Carpeta de lanzadores (defecto: ~/.local/share/applications)",
    )
    parser.add_argument(
        "--browser", default="firefox-esr",
        help="Navegador a lanzar (defecto: firefox-esr, el de la imagen)",
    )
    args = parser.parse_args(argv)
    try:
        desktop = create_entry(args.name, args.url, args.out_dir, browser=args.browser)
    except (ValueError, OSError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    print(desktop)
    icon_path = desktop.parent / "icons" / f"{desktop.stem}.png"
    if icon_path.exists():
        print(icon_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
