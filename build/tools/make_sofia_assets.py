#!/usr/bin/env python3
"""Generate Sofia brand assets procedurally with PIL (supersampled AA).

Binding brand (user 2026-12-11 BRAND REVERT): CLASSIC previous
mark - gradient squircle tile + geometric diamond, clean wordmark
measured: deep blue->violet gradient, small gold diamond centered
above the wordmark at (0.499, 0.305), white brush-script wordmark,
small "sistema operativo" under it, soft glows + tiny star dots) -
as ONE continuous mark across the boot chain:
  GRUB splash (config/bootloaders/splash.svg, same composition;
  wordmark embedded as a baked PNG strip because build-host font
  availability for rsvg-convert cannot be assumed) ->
  Plymouth watermark (diamond + baked manuscript wordmark at
  512-safe scale; sofia.plymouth keeps NO Title text, known-good
  alignments .382/.382/.68 untouched) ->
  desktop wallpaper (same E scene full-bleed) ->
  icons (sofia.png diamond tile; sofia-gemini.png diamond+dot tile,
  NO star/sparkle anywhere).
Supersedes Proposal G (tile-S) and the E brush-script variant.
Own drawing only: vertical E gradient (#1E1B5A -> #573BB3 sampled
from the E proposal), soft blurred glows, seeded star dots, gold
diamond polygon, brush-script wordmark rendered as pixels at
generation time (Brush Script MT / Mistral from the generation
host's font set; font files are never shipped - only PNG pixels).
Everything drawn supersampled and LANCZOS-downscaled.

Outputs (relative to build/ root = parent of tools/):
  config/bootloaders/splash.svg
      640x480 E composition; wordmark+subtitle embedded as base64
      PNG strip (live-build renders via rsvg-convert to splash.png)
  config/includes.chroot/usr/share/plymouth/themes/sofia/background.png
      1280x720 E gradient scene (plymouth two-step paints the
      gradient from BackgroundStart/EndColor; this ships small)
  config/includes.chroot/usr/share/plymouth/themes/sofia/watermark.png
      512x512 transparent: gold diamond + white brush "Sofia" +
      small subtitle (512 = last-known-good size; 1024 aborted
      plymouthd two-step, see SESSION.md splashfix rounds)
  config/includes.chroot/usr/share/plymouth/themes/sofia/sofia-logo.png
      (same artwork as watermark.png)
  config/includes.chroot/usr/share/wallpapers/sofia/contents/images/1920x1080.png
      full E scene with logo (desktop wallpaper)
  config/includes.chroot/usr/share/icons/hicolor/<s>x<s>/apps/sofia.png
      diamond tile (E gradient squircle, white diamond, dot center)
  config/includes.chroot/usr/share/icons/hicolor/<s>x<s>/apps/sofia-gemini.png
      diamond+dot tile (bright tile gradient, white diamond, dot)
      for s in 512,256,128,64,48,32 - NO star/sparkle mark
  .../sofia-spotify.png, .../sofia-youtube.png (unchanged core-base
      generic glyphs, no brand logos)
  .../sofia-reloj.png, .../sofia-calculadora.png, .../sofia-notas.png
      (Task 6/7 own-app tiles: clock ring+hands, calculator body,
      note page — own-drawn geometric glyphs on brand squircles)
  .../sofia-archivos.png, .../sofia-ajustes.png, .../sofia-fotos.png
      (Task 8 launcher tiles: folder / gear / picture glyphs)

Usage: python3 tools/make_sofia_assets.py   (from build/ root, with PIL)
"""
import base64
import io
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
THEME = os.path.join(
    ROOT, "config/includes.chroot/usr/share/plymouth/themes/sofia")
ICON_ROOT = os.path.join(
    ROOT, "config/includes.chroot/usr/share/icons/hicolor")
WALLPAPER = os.path.join(
    ROOT, "config/includes.chroot/usr/share/wallpapers/sofia/contents/"
          "images/1920x1080.png")
GRUB_SVG = os.path.join(ROOT, "config/bootloaders/splash.svg")

SS = 3  # supersample factor for the logo artwork
# E-proposal palette (sampled from sofia-E-gold-script.png:
# TL (30,27,90), BL (87,59,179), diamond core ~ (236,196,102)).
E_TOP = (30, 27, 90)      # 0x1E1B5A
E_BOTTOM = (87, 59, 179)  # 0x573BB3
E_MID = (58, 43, 135)
GOLD = (236, 196, 102)
WHITE = (255, 255, 255)
# Bright tile gradient (sofia-gemini diamond tile; pre-E tile family).
TILE_TOP = (53, 196, 255)
TILE_MID = (122, 63, 242)
TILE_BOT = (255, 95, 158)

# Brush-script wordmark fonts, generation-host only (pixels baked
# into PNGs; no font file shipped). Windows font dir works from
# WSL (/mnt/c/...) and from a Windows python (C:\\...).
SCRIPT_FONT_CANDIDATES = [
    "/mnt/c/Windows/Fonts/BRUSHSCI.TTF",
    "C:/Windows/Fonts/BRUSHSCI.TTF",
    "/mnt/c/Windows/Fonts/MISTRAL.TTF",
    "C:/Windows/Fonts/MISTRAL.TTF",
    "/mnt/c/Windows/Fonts/segoeprb.ttf",
    "C:/Windows/Fonts/segoeprb.ttf",
    "/mnt/c/Windows/Fonts/PRISTINA.TTF",
    "C:/Windows/Fonts/PRISTINA.TTF",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]
SANS_FONT_CANDIDATES = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/mnt/c/Windows/Fonts/arial.ttf",
    "C:/Windows/Fonts/arial.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]


def lerp3(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def v_gradient(w, h, stops):
    """stops: [(pos0to1, rgb), ...] -> RGB image w x h."""
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        t = y / float(max(h - 1, 1))
        c = stops[-1][1]
        for i in range(len(stops) - 1):
            t0, c0 = stops[i]
            t1, c1 = stops[i + 1]
            if t0 <= t <= t1:
                c = lerp3(c0, c1, (t - t0) / max(t1 - t0, 1e-9))
                break
        for x in range(w):
            px[x, y] = c
    return img


def _fit_font(candidates, px_size, max_width, word):
    probe = ImageDraw.Draw(Image.new("RGBA", (8, 8)))
    for path in candidates:
        if not os.path.exists(path):
            continue
        size = px_size
        while size > 8:
            font = ImageFont.truetype(path, size)
            bbox = probe.textbbox((0, 0), word, font=font)
            if bbox[2] - bbox[0] <= max_width:
                print("font: %s at %dpx (fit<=%dpx for %r)"
                      % (path, size, max_width, word))
                return font
            size = int(size * 0.92)
        font = ImageFont.truetype(path, max(8, size))
        print("font: %s at %dpx (smallest tried)" % (path, size))
        return font
    raise FileNotFoundError("no font found; tried %r" % (candidates,))


def _draw_centered(d, s, word, font, center_y_final, fill, shadow=True):
    bbox = d.textbbox((0, 0), word, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    tx = (s - tw) // 2 - bbox[0]
    ty = center_y_final * SS - th // 2 - bbox[1]
    if shadow:
        d.text((tx + SS * 2, ty + SS * 2), word, font=font,
               fill=(10, 10, 40, 140))
    d.text((tx, ty), word, font=font, fill=fill)


def _diamond(d, cx, cy, r, fill):
    d.polygon([(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)],
              fill=fill)


def _e_scene(w, h, with_logo):
    """E scene at final size w x h: deep gradient, soft glows,
    seeded star dots, optional diamond+wordmark+subtitle logo."""
    ss = 2
    grad = v_gradient(w * ss, h * ss, [(0.0, E_TOP), (1.0, E_BOTTOM)])
    overlay = Image.new("RGBA", grad.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)
    # Soft glow blobs (E: upper-left large, lower-right medium).
    for (fx, fy, r, col) in [
            (0.16, 0.30, 0.20, (190, 180, 255, 26)),
            (0.80, 0.68, 0.23, (170, 150, 255, 20)),
            (0.50, 0.45, 0.30, (255, 255, 255, 10))]:
        cx, cy, rr = fx * w * ss, fy * h * ss, r * min(w, h) * ss
        d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=col)
    overlay = overlay.filter(ImageFilter.GaussianBlur(radius=30 * ss))
    out = Image.alpha_composite(grad.convert("RGBA"), overlay)
    d = ImageDraw.Draw(out)
    # Seeded star dots (E texture: many tiny white specks).
    rng = random.Random(20261210)
    for _ in range(int(w * h / 9000)):
        x = rng.randint(0, w * ss - 1)
        y = rng.randint(0, h * ss - 1)
        r = rng.choice([1, 1, 2]) * ss
        a = rng.randint(50, 170)
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, a))
    if with_logo:
        # CLASSIC mark (2026-12-11 revert): bright gradient squircle
        # tile with white diamond+dot, center (0.499, 0.315) of the
        # frame, clean sans "SofIA" wordmark below.
        tile_final = int(0.19 * w)
        tile = draw_diamond_icon(tile_final,
                                 [(0.0, TILE_TOP), (0.5, TILE_MID),
                                  (1.0, TILE_BOT)], TILE_TOP)
        tile = tile.resize((tile_final * ss, tile_final * ss),
                           Image.LANCZOS)
        tcx, tcy = int(0.499 * w * ss), int(0.315 * h * ss)
        out.alpha_composite(tile, (tcx - tile.width // 2,
                                   tcy - tile.height // 2))
        d = ImageDraw.Draw(out)
        # Clean sans wordmark, white, baked pixels.
        tw = int(0.34 * w * ss)
        size = int(0.16 * h * ss)
        font = _fit_font(SANS_FONT_CANDIDATES, size, tw, "SofIA")
        bbox = d.textbbox((0, 0), "SofIA", font=font)
        bw, bh = bbox[2] - bbox[0], bbox[3] - bbox[1]
        tx = int(0.499 * w * ss) - bw // 2 - bbox[0]
        ty = int(0.565 * h * ss) - bh // 2 - bbox[1]
        d.text((tx + 2 * ss, ty + 2 * ss), "SofIA", font=font,
               fill=(10, 10, 40, 120))
        d.text((tx, ty), "SofIA", font=font, fill=WHITE + (255,))
        # Small subtitle under the wordmark.
        fsub = _fit_font(SANS_FONT_CANDIDATES, int(0.030 * h * ss),
                         int(0.30 * w * ss), "sistema operativo")
        bbox = d.textbbox((0, 0), "sistema operativo", font=fsub)
        tx = int(0.499 * w * ss) - (bbox[2] - bbox[0]) // 2 - bbox[0]
        ty = int(0.66 * h * ss) - (bbox[3] - bbox[1]) // 2 - bbox[1]
        d.text((tx, ty), "sistema operativo", font=fsub,
               fill=(230, 233, 255, 240))
    return out.convert("RGB").resize((w, h), Image.LANCZOS)


def make_background():
    out = _e_scene(1920, 1080, with_logo=False).resize((1280, 720),
                                                       Image.LANCZOS)
    path = os.path.join(THEME, "background.png")
    out.save(path, optimize=True)
    print("wrote %s (%dx%d, %d bytes)" % (path, 1280, 720,
                                          os.path.getsize(path)))


def make_wallpaper():
    out = _e_scene(1920, 1080, with_logo=True)
    os.makedirs(os.path.dirname(WALLPAPER), exist_ok=True)
    out.save(WALLPAPER, optimize=True)
    print("wrote %s (%dx%d, %d bytes)" % (WALLPAPER, 1920, 1080,
                                          os.path.getsize(WALLPAPER)))


def draw_artwork(size):
    """CLASSIC mark at 512-safe scale: bright gradient squircle
    tile (white diamond + dot) above clean sans 'SofIA' wordmark
    + small subtitle on transparency (plymouth composites over
    background). NO Title text (baked pixels only). Tile width
    0.52*size, tile center y 0.30*size, wordmark center y
    0.66*size, subtitle center y 0.80*size."""
    s = size * SS
    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(canvas)

    def sc(v):
        return v * SS

    # Bright tile (gradient squircle + white diamond + dot),
    # width 0.52*size, center (0.5, 0.30) of the canvas.
    tile_final = int(size * 0.52)
    tile = draw_diamond_icon(tile_final,
                             [(0.0, TILE_TOP), (0.5, TILE_MID),
                              (1.0, TILE_BOT)], TILE_TOP)
    tile = tile.resize((tile_final * SS, tile_final * SS),
                       Image.LANCZOS)
    canvas.alpha_composite(tile, (s // 2 - tile.width // 2,
                                  sc(int(size * 0.30)) - tile.height // 2))
    d = ImageDraw.Draw(canvas)
    # Clean sans wordmark, white, fit to 0.62 of the canvas.
    font_w = _fit_font(SANS_FONT_CANDIDATES, sc(int(size * 0.20)),
                       int(s * 0.62), "SofIA")
    _draw_centered(d, s, "SofIA", font_w, int(size * 0.66),
                   WHITE + (255,))
    # Small subtitle under the wordmark.
    fsub = _fit_font(SANS_FONT_CANDIDATES, sc(int(size * 0.045)),
                     int(s * 0.66), "sistema operativo")
    bbox = d.textbbox((0, 0), "sistema operativo", font=fsub)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    tx = (s - tw) // 2 - bbox[0]
    ty = sc(int(size * 0.80)) - th // 2 - bbox[1]
    d.text((tx, ty), "sistema operativo", font=fsub,
           fill=(230, 233, 255, 240))
    return canvas.resize((size, size), Image.LANCZOS)


def make_logo():
    # Watermark/logo: CLASSIC 512 artwork scaled onto a 1600x900
    # transparent canvas (proven size in the shipped ISO; the
    # 1024 square watermark aborted plymouthd two-step in Dec-10
    # splashfix rounds). Scale chosen so the tile renders ~360px
    # wide and its center lands at splash fraction (0.5, 0.275):
    # tile center in art = (0.5, 0.30)*512, tile width 0.52*512.
    art = draw_artwork(512)
    scale = 360.0 / (0.52 * 512)
    scaled_w = int(round(512 * scale))
    scaled = art.resize((scaled_w, scaled_w), Image.LANCZOS)
    canvas = Image.new("RGBA", (1600, 900), (0, 0, 0, 0))
    ox = (1600 - scaled_w) // 2
    oy = int(round(0.275 * 900 - 0.30 * scaled_w))
    canvas.alpha_composite(scaled, (ox, oy))
    save(canvas, os.path.join(THEME, "watermark.png"))
    save(canvas, os.path.join(THEME, "sofia-logo.png"))


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)
    print("wrote %s (%dx%d, %d bytes)" % (path, img.size[0], img.size[1],
                                          os.path.getsize(path)))


def draw_diamond_icon(size, stops, dot_rgb):
    """Full-bleed gradient squircle + white diamond with center dot
    (diamond+dot tile; NO star/sparkle). Legible down to 32px."""
    s = size * SS
    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    grad = v_gradient(s, s, stops).convert("RGBA")
    mask = Image.new("L", (s, s), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle([0, 0, s, s], radius=int(s * 0.24), fill=255)
    canvas = Image.composite(grad, canvas, mask)
    d = ImageDraw.Draw(canvas)
    r_d = int(s * 0.27)
    _diamond(d, s // 2, s // 2, r_d, WHITE + (255,))
    r_dot = int(s * 0.075)
    d.ellipse([s // 2 - r_dot, s // 2 - r_dot,
               s // 2 + r_dot, s // 2 + r_dot], fill=dot_rgb + (255,))
    return canvas.resize((size, size), Image.LANCZOS)


def make_tile_icons():
    # sofia.png: diamond tile on the deep E gradient (dot in E mid).
    # sofia-gemini.png: diamond+dot tile on the bright tile gradient
    # (dot in TILE cyan). No star/sparkle mark anywhere.
    for sz in (512, 256, 128, 64, 48, 32):
        save(draw_diamond_icon(sz, [(0.0, E_TOP), (1.0, E_BOTTOM)],
                               E_MID),
             os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                          "sofia.png"))
        save(draw_diamond_icon(sz, [(0.0, TILE_TOP), (0.5, TILE_MID),
                                    (1.0, TILE_BOT)], TILE_TOP),
             os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                          "sofia-gemini.png"))


def _squircle_tile(size, stops):
    """Full-bleed squircle tile canvas at supersampled size."""
    s = size * SS
    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    grad = v_gradient(s, s, stops).convert("RGBA")
    mask = Image.new("L", (s, s), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle([0, 0, s, s], radius=int(s * 0.24), fill=255)
    return Image.composite(grad, canvas, mask)


def draw_spotify_icon(size):
    """Full-bleed green-gradient squircle + white generic music note
    (own-drawn eighth notes; no brand logo/trademark shapes)."""
    s = size * SS
    canvas = _squircle_tile(size, [(0.0, (18, 84, 48)), (0.55, (24, 130, 66)),
                                   (1.0, (46, 176, 92))])
    d = ImageDraw.Draw(canvas)

    def u(v):
        return int(s * v)

    white = (255, 255, 255, 255)
    # Two eighth notes: note heads (ellipses), stems, shared beam.
    for cx in (0.36, 0.62):
        hx, hy = u(cx), u(0.72)
        hrx, hry = u(0.105), u(0.075)
        d.ellipse([hx - hrx, hy - hry, hx + hrx, hy + hry], fill=white)
        sx = hx + hrx - u(0.018)
        d.rectangle([sx, u(0.30), sx + u(0.045), hy], fill=white)
    d.polygon([(u(0.445), u(0.30)), (u(0.665), (0.225 * s)),
               (u(0.665), u(0.345)), (u(0.445), u(0.42))], fill=white)
    return canvas.resize((size, size), Image.LANCZOS)


def draw_youtube_icon(size):
    """Full-bleed crimson-gradient squircle + white screen outline with
    a centered play triangle (generic own-drawn glyph; no brand logo
    or wordmark)."""
    s = size * SS
    canvas = _squircle_tile(size, [(0.0, (96, 16, 20)), (0.55, (150, 24, 28)),
                                   (1.0, (196, 40, 36))])
    d = ImageDraw.Draw(canvas)

    def u(v):
        return int(s * v)

    white = (255, 255, 255, 255)
    # Screen outline (rounded rectangle stroke).
    x0, y0, x1, y1 = u(0.16), u(0.26), u(0.84), u(0.74)
    wline = max(2, u(0.045))
    d.rounded_rectangle([x0, y0, x1, y1], radius=u(0.09), outline=white,
                        width=wline)
    # Centered play triangle.
    cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
    tw, th = u(0.15), u(0.17)
    d.polygon([(cx - tw, cy - th), (cx - tw, cy + th),
               (cx + tw + u(0.04), cy)], fill=white)
    return canvas.resize((size, size), Image.LANCZOS)


def make_spotify_icons():
    for sz in (512, 256, 128, 64, 48, 32):
        path = os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                            "sofia-spotify.png")
        save(draw_spotify_icon(sz), path)


def make_youtube_icons():
    for sz in (512, 256, 128, 64, 48, 32):
        path = os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                            "sofia-youtube.png")
        save(draw_youtube_icon(sz), path)


def draw_clock_icon(size):
    """Deep-gradient squircle + white clock ring with hands (own-drawn
    geometric glyph: ring, hour hand to 10, minute hand up, center dot).
    Reloj app tile (sofia-reloj.png)."""
    s = size * SS
    canvas = _squircle_tile(size, [(0.0, E_TOP), (1.0, E_BOTTOM)])
    d = ImageDraw.Draw(canvas)

    def u(v):
        return int(s * v)

    white = (255, 255, 255, 255)
    cx, cy, r = u(0.50), u(0.50), u(0.27)
    lw = max(2, u(0.055))
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=white, width=lw)
    # Hands: hour toward 10 (upper-left), minute toward 12 (up).
    hx, hy = u(0.405), u(0.415)
    mx, my = u(0.50), u(0.285)
    d.line([cx, cy, hx, hy], fill=white, width=max(2, u(0.07)))
    d.line([cx, cy, mx, my], fill=white, width=max(2, u(0.07)))
    for (px, py) in ((hx, hy), (mx, my)):
        rr = u(0.038)
        d.ellipse([px - rr, py - rr, px + rr, py + rr], fill=white)
    rr = u(0.055)
    d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=GOLD + (255,))
    return canvas.resize((size, size), Image.LANCZOS)


def draw_calc_icon(size):
    """Bright-tile gradient squircle + white calculator body, violet
    screen and navy button dots (own-drawn geometric glyph).
    Calculadora app tile (sofia-calculadora.png)."""
    s = size * SS
    canvas = _squircle_tile(size, [(0.0, TILE_TOP), (0.5, TILE_MID),
                                     (1.0, TILE_BOT)])
    d = ImageDraw.Draw(canvas)

    def u(v):
        return int(s * v)

    white = (255, 255, 255, 255)
    navy = (35, 39, 61, 255)
    d.rounded_rectangle([u(0.27), u(0.16), u(0.73), u(0.86)],
                        radius=u(0.07), fill=white)
    d.rounded_rectangle([u(0.345), u(0.235), u(0.655), u(0.375)],
                        radius=u(0.04), fill=(122, 63, 242, 255))
    for ry in (0.50, 0.635, 0.77):
        for cx in (0.375, 0.50, 0.625):
            rr = u(0.042)
            px, py = u(cx), u(ry)
            d.ellipse([px - rr, py - rr, px + rr, py + rr], fill=navy)
    return canvas.resize((size, size), Image.LANCZOS)


def draw_note_icon(size):
    """Violet->pink gradient squircle + white note page with folded
    corner and text lines (own-drawn geometric glyph).
    Notas app tile (sofia-notas.png)."""
    s = size * SS
    canvas = _squircle_tile(size, [(0.0, (58, 43, 135)),
                                     (0.55, (122, 63, 242)),
                                     (1.0, (255, 95, 158))])
    d = ImageDraw.Draw(canvas)

    def u(v):
        return int(s * v)

    white = (255, 255, 255, 255)
    x0, y0, x1, y1 = u(0.29), u(0.15), u(0.71), u(0.87)
    d.rounded_rectangle([x0, y0, x1, y1], radius=u(0.06), fill=white)
    # Folded top-right corner.
    f = u(0.15)
    d.polygon([(x1 - f, y0), (x1, y0 + f), (x1 - f, y0 + f)],
              fill=(196, 205, 232, 255))
    # Text lines: dark title, then violet body lines.
    d.rounded_rectangle([u(0.365), u(0.325), u(0.545), u(0.375)],
                        radius=u(0.025), fill=(35, 39, 61, 255))
    for (ly, lx1) in ((0.45, 0.635), (0.555, 0.635), (0.66, 0.53)):
        d.rounded_rectangle([u(0.365), u(ly), u(lx1), u(ly + 0.05)],
                            radius=u(0.025), fill=(122, 63, 242, 255))
    return canvas.resize((size, size), Image.LANCZOS)


def draw_folder_icon(size):
    """Cyan->blue->violet gradient squircle + white/pale folder
    (own-drawn geometric glyph: back panel with tab, front flap,
    blue seam). Archivos launcher tile (sofia-archivos.png)."""
    s = size * SS
    canvas = _squircle_tile(size, [(0.0, (53, 196, 255)),
                                     (0.55, (56, 130, 246)),
                                     (1.0, (58, 43, 135))])
    d = ImageDraw.Draw(canvas)

    def u(v):
        return int(s * v)

    white = (255, 255, 255, 255)
    pale = (205, 225, 255, 255)
    # Back panel and its raised tab.
    d.rounded_rectangle([u(0.18), u(0.30), u(0.82), u(0.74)],
                        radius=u(0.05), fill=white)
    d.rounded_rectangle([u(0.18), u(0.24), u(0.45), u(0.38)],
                        radius=u(0.04), fill=white)
    # Front flap, slightly paler, with a blue seam under the tab.
    d.rounded_rectangle([u(0.14), u(0.42), u(0.86), u(0.78)],
                        radius=u(0.05), fill=pale)
    d.rectangle([u(0.18), u(0.395), u(0.82), u(0.43)],
                fill=(56, 130, 246, 255))
    return canvas.resize((size, size), Image.LANCZOS)


def draw_gear_icon(size):
    """Slate->violet gradient squircle + white gear (own-drawn
    geometric glyph: 8 teeth computed as a polygon, filled center
    hole in mid violet, white hub dot). Ajustes tile
    (sofia-ajustes.png)."""
    s = size * SS
    canvas = _squircle_tile(size, [(0.0, (35, 39, 61)),
                                     (0.55, (58, 43, 135)),
                                     (1.0, (122, 63, 242))])
    d = ImageDraw.Draw(canvas)

    def u(v):
        return int(s * v)

    white = (255, 255, 255, 255)
    cx, cy = u(0.50), u(0.50)
    r_out, r_in = u(0.30), u(0.225)
    pts = []
    for i in range(8):
        a = math.radians(i * 45 - 90)
        for off, r in ((-12, r_out), (12, r_out), (20, r_in), (25, r_in)):
            ang = a + math.radians(off)
            pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
    d.polygon(pts, fill=white)
    hr = u(0.115)
    d.ellipse([cx - hr, cy - hr, cx + hr, cy + hr],
              fill=(58, 43, 135, 255))
    rr = u(0.042)
    d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=white)
    return canvas.resize((size, size), Image.LANCZOS)


def draw_image_icon(size):
    """Pink->violet->cyan gradient squircle + white picture frame
    with dark inner scene, gold sun and white mountain peaks
    (own-drawn geometric glyph). Fotos tile (sofia-fotos.png)."""
    s = size * SS
    canvas = _squircle_tile(size, [(0.0, (255, 95, 158)),
                                     (0.5, (122, 63, 242)),
                                     (1.0, (53, 196, 255))])
    d = ImageDraw.Draw(canvas)

    def u(v):
        return int(s * v)

    white = (255, 255, 255, 255)
    d.rounded_rectangle([u(0.19), u(0.25), u(0.81), u(0.75)],
                        radius=u(0.06), fill=white)
    d.rectangle([u(0.265), u(0.325), u(0.735), u(0.675)],
                fill=(30, 27, 90, 255))
    # Gold sun, upper right inside the scene.
    sr = u(0.055)
    sx, sy = u(0.635), u(0.45)
    d.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=GOLD + (255,))
    # Mountain peaks along the bottom of the scene.
    d.polygon([(u(0.265), u(0.675)), (u(0.42), u(0.50)),
               (u(0.53), u(0.60)), (u(0.62), u(0.52)),
               (u(0.735), u(0.675))], fill=white)
    return canvas.resize((size, size), Image.LANCZOS)


def make_task8_icons():
    # Task 8 launcher tiles: Archivos / Ajustes / Fotos.
    for sz in (512, 256, 128, 64, 48, 32):
        save(draw_folder_icon(sz),
             os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                          "sofia-archivos.png"))
        save(draw_gear_icon(sz),
             os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                          "sofia-ajustes.png"))
        save(draw_image_icon(sz),
             os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                          "sofia-fotos.png"))


def make_app_icons():
    # Task 6/7 own-app tiles: Reloj / Calculadora / Notas.
    for sz in (512, 256, 128, 64, 48, 32):
        save(draw_clock_icon(sz),
             os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                          "sofia-reloj.png"))
        save(draw_calc_icon(sz),
             os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                          "sofia-calculadora.png"))
        save(draw_note_icon(sz),
             os.path.join(ICON_ROOT, "%dx%d" % (sz, sz), "apps",
                          "sofia-notas.png"))


def _wordmark_strip_png():
    """Transparent PNG strip: brush 'Sofia' (white) + subtitle,
    rendered for embedding in the GRUB splash.svg (build-host font
    availability for rsvg-convert cannot be assumed, so the text is
    baked pixels, not SVG <text>). Final size 640x220 (rendered 2x)."""
    w2, h2 = 1280, 440
    canvas = Image.new("RGBA", (w2, h2), (0, 0, 0, 0))
    d = ImageDraw.Draw(canvas)
    font = _fit_font(SANS_FONT_CANDIDATES, int(0.42 * h2),
                     int(0.92 * w2), "SofIA")
    bbox = d.textbbox((0, 0), "SofIA", font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    tx = (w2 - tw) // 2 - bbox[0]
    ty = int(0.44 * h2) - th // 2 - bbox[1]
    d.text((tx + 6, ty + 6), "SofIA", font=font, fill=(10, 10, 40, 120))
    d.text((tx, ty), "SofIA", font=font, fill=WHITE + (255,))
    fsub = _fit_font(SANS_FONT_CANDIDATES, int(0.11 * h2),
                     int(0.62 * w2), "sistema operativo")
    bbox = d.textbbox((0, 0), "sistema operativo", font=fsub)
    tx = (w2 - (bbox[2] - bbox[0])) // 2 - bbox[0]
    ty = int(0.80 * h2) - (bbox[3] - bbox[1]) // 2 - bbox[1]
    d.text((tx, ty), "sistema operativo", font=fsub,
           fill=(230, 233, 255, 240))
    out = canvas.resize((640, 220), Image.LANCZOS)
    buf = io.BytesIO()
    out.save(buf, format="PNG", optimize=True)
    return base64.b64encode(buf.getvalue()).decode("ascii")


def make_grub_splash():
    """GRUB/isolinux splash.svg (640x480): E composition - deep
    gradient, soft glows, star dots, gold diamond, embedded baked
    wordmark strip. live-build renders it via rsvg-convert
    (config/bootloaders/splash.svg is the last source searched)."""
    b64 = _wordmark_strip_png()
    rng = random.Random(20261210)
    dots = []
    for _ in range(42):
        cx = rng.randint(8, 632)
        cy = rng.randint(8, 472)
        r = rng.choice([1, 1, 2])
        op = "%.2f" % rng.uniform(0.25, 0.75)
        dots.append('<circle cx="%d" cy="%d" r="%d" '
                    'style="fill:#ffffff;fill-opacity:%s"/>' % (cx, cy, r, op))
    # CLASSIC tile: bright gradient squircle 132x132 at center
    # (320, 132) (splash fraction (0.5, 0.275)), white diamond
    # half-diag 36 + cyan center dot r10.
    diamond = "320,96 356,132 320,168 284,132"
    svg = """<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<!-- SofIA bootloader splash (640x480). CLASSIC tile variant
     (user binding 2026-12-11): deep blue->violet gradient, bright
     squircle tile with white diamond, baked clean SofIA wordmark
     (embedded PNG strip - no font
     dependency at rsvg-convert time), one continuous mark with
     the Plymouth watermark and desktop icons. Generated by
     tools/make_sofia_assets.py - do not edit by hand. -->
<svg version="1.1" id="sofia-splash" height="480" width="640"
     viewBox="0 0 640 480"
     xmlns="http://www.w3.org/2000/svg"
     xmlns:xlink="http://www.w3.org/1999/xlink">
  <defs id="defs1">
    <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
      <stop id="stop1" style="stop-color:#1E1B5A;stop-opacity:1" offset="0"/>
      <stop id="stop2" style="stop-color:#573BB3;stop-opacity:1" offset="1"/>
    </linearGradient>
    <linearGradient id="tilegrad" x1="0" y1="0" x2="0" y2="1">
      <stop id="tstop1" style="stop-color:#35C4FF;stop-opacity:1" offset="0"/>
      <stop id="tstop2" style="stop-color:#7A3FF2;stop-opacity:1" offset="0.5"/>
      <stop id="tstop3" style="stop-color:#FF5F9E;stop-opacity:1" offset="1"/>
    </linearGradient>
    <filter id="soft" x="-60%%" y="-60%%" width="220%%" height="220%%">
      <feGaussianBlur stdDeviation="18"/>
    </filter>
  </defs>
  <rect id="rect1" width="640" height="480" x="0" y="0" style="fill:url(#bg)"/>
  <g filter="url(#soft)">
    <circle id="glow1" cx="120" cy="130" r="110" style="fill:#beb4ff;fill-opacity:0.10"/>
    <circle id="glow2" cx="520" cy="350" r="130" style="fill:#aa96ff;fill-opacity:0.09"/>
  </g>
  %s
  <rect id="tile" x="254" y="66" width="132" height="132" rx="32" style="fill:url(#tilegrad)"/>
  <polygon id="diamond" points="%s" style="fill:#ffffff"/>
  <circle id="diamond-dot" cx="320" cy="132" r="10" style="fill:#35C4FF"/>
  <image id="wordmark" x="100" y="208" width="440" height="151"
         href="data:image/png;base64,%s"
         xlink:href="data:image/png;base64,%s"/>
</svg>
""" % ("\n  ".join(dots), diamond, b64, b64)
    with open(GRUB_SVG, "w") as fh:
        fh.write(svg)
    print("wrote %s (%d bytes)" % (GRUB_SVG, os.path.getsize(GRUB_SVG)))


if __name__ == "__main__":
    make_background()
    make_wallpaper()
    make_logo()
    make_tile_icons()
    make_spotify_icons()
    make_youtube_icons()
    make_app_icons()
    make_task8_icons()
    make_grub_splash()
