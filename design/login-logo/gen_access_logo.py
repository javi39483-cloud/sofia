#!/usr/bin/env python3
"""Generate the redesigned SofIA OS-access logo (staging proposal).

Deterministic, PIL-only. Run from this folder:
    python gen_access_logo.py
All outputs land next to this script (E:\\genesis\\design\\login-logo\\).
Nothing outside this folder is written. Font files are never shipped:
the wordmark is baked into PNG pixels at generation time (same proven
pattern as build/tools/make_sofia_assets.py for GRUB/Plymouth).

Brand lock honoured: classic gradient squircle tile + white diamond +
centre dot, baked wordmark "SofIA" (IA capitals), no star/sparkle,
no "by Gemini", Spanish descriptor only in the 512 hero lockup.

Changes vs the shipped access mark (see DESIGN.md for audit/ratios):
  * Tile gradient top #35C4FF -> brand blue #388CF8 (shell token family
    #388CF8 -> #7A3FF2). White diamond vs tile top: 2.00:1 -> 3.35:1.
  * Centre dot #35C4FF -> #388CF8 (on white diamond: 2.00:1 -> 3.35:1).
  * Diamond widened (half-diag 0.27 -> 0.315 of tile) and corners
    rounded; dot enlarged (diam 0.15 -> 0.20 of tile at hero size).
  * Wordmark: regular -> BOLD, tracking separates the f|I pair so the
    locked capitals "IA" read at distance. Hard offset shadow removed.
  * No baked subtitle in Plymouth/GRUB/small sizes (it was a thin
    smudge at boot distance); subtitle kept only in the 512 lockup.
  * Optical sizing per size: tile share, diamond and dot grow as the
    canvas shrinks; the 32px asset is tile-only (wordmark minimum).
  * Plymouth file keeps the EXISTING on-disk canvas 1600x900 and the
    existing tile centre (0.5, 0.275 of canvas). No Title= anywhere.
"""
import base64
import io
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = os.path.dirname(os.path.abspath(__file__))

# --- tokens (hex; OKLCH measured in DESIGN.md) --------------------------
BLUE = (56, 140, 248)        # #388CF8 brand blue (shell sofiaBlue)
VIOLET = (122, 63, 242)      # #7A3FF2 brand violet (shell sofiaViolet)
PINK = (255, 95, 158)        # #FF5F9E classic tile bottom
TILE_STOPS = [(0.0, BLUE), (0.52, VIOLET), (1.0, PINK)]
WHITE = (255, 255, 255)
DOT = BLUE                   # centre dot (was sky cyan #35C4FF)
SUBTLE = (230, 233, 255)     # subtitle tint (unchanged)
BG_TOP = (30, 27, 90)        # Plymouth BackgroundStartColor #1E1B5A
BG_BOT = (87, 59, 179)       # Plymouth BackgroundEndColor #573BB3

FONT_BOLD_CANDIDATES = [
    "C:/Windows/Fonts/segoeuib.ttf",          # Segoe UI Bold (this host)
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "C:/Windows/Fonts/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf",
    "C:/Windows/Fonts/NotoSans-Bold.ttf",
    "C:/Windows/Fonts/arialbd.ttf",
]
FONT_REG_CANDIDATES = [
    "C:/Windows/Fonts/segoeui.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "C:/Windows/Fonts/DejaVuSans.ttf",
    "C:/Windows/Fonts/arial.ttf",
]
_CHOSEN = {}


def load_font(size, bold=True):
    key = "bold" if bold else "reg"
    cands = FONT_BOLD_CANDIDATES if bold else FONT_REG_CANDIDATES
    for path in cands:
        if os.path.exists(path):
            _CHOSEN[key] = path
            return ImageFont.truetype(path, size)
    # last resort: PIL default (will look substituted; logged)
    _CHOSEN[key] = "<PIL default - NO bold font found>"
    return ImageFont.load_default()


def lerp3(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def v_gradient(w, h, stops):
    col = Image.new("RGB", (1, h))
    px = col.load()
    for y in range(h):
        t = y / float(max(h - 1, 1))
        c = stops[-1][1]
        for i in range(len(stops) - 1):
            t0, c0 = stops[i]
            t1, c1 = stops[i + 1]
            if t0 <= t <= t1:
                c = lerp3(c0, c1, (t - t0) / max(t1 - t0, 1e-9))
                break
        px[0, y] = c
    return col.resize((w, h), Image.BILINEAR)


def rounded_diamond(cx, cy, hd, cut_frac=0.16, steps=7):
    """Diamond vertices with quadratically rounded corners (points)."""
    verts = [(cx, cy - hd), (cx + hd, cy), (cx, cy + hd), (cx - hd, cy)]
    pts = []
    for i, v in enumerate(verts):
        prev = verts[i - 1]
        nxt = verts[(i + 1) % 4]
        a = (v[0] + (prev[0] - v[0]) * cut_frac,
             v[1] + (prev[1] - v[1]) * cut_frac)
        b = (v[0] + (nxt[0] - v[0]) * cut_frac,
             v[1] + (nxt[1] - v[1]) * cut_frac)
        for s in range(steps + 1):
            t = s / float(steps)
            x = (1 - t) ** 2 * a[0] + 2 * (1 - t) * t * v[0] + t ** 2 * b[0]
            y = (1 - t) ** 2 * a[1] + 2 * (1 - t) * t * v[1] + t ** 2 * b[1]
            pts.append((x, y))
    return pts


def tile_image(size, diamond_frac=0.315, dot_frac=0.20, diamond_cut=0.07):
    """Gradient squircle tile + white diamond + blue dot.
    Drawn supersampled (4x <=256px, 3x above), LANCZOS downscaled.
    v1 rim strokes (dark keyline + inner light rim) were REMOVED in
    v2: at contact-sheet size they read as a cheap double chrome
    frame. Edge definition now comes from the soft shadow in
    lockups/Plymouth and the deepened top stop (#388CF8)."""
    ss = 4 if size <= 256 else 3
    s = size * ss
    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    grad = v_gradient(s, s, TILE_STOPS).convert("RGBA")
    mask = Image.new("L", (s, s), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle([0, 0, s, s], radius=int(s * 0.24), fill=255)
    canvas = Image.composite(grad, canvas, mask)
    d = ImageDraw.Draw(canvas)
    hd = s * diamond_frac
    d.polygon(rounded_diamond(s / 2.0, s / 2.0, hd, cut_frac=diamond_cut),
              fill=WHITE + (255,))
    r_dot = s * dot_frac / 2.0
    cx = cy = s / 2.0
    d.ellipse([cx - r_dot, cy - r_dot, cx + r_dot, cy + r_dot],
              fill=DOT + (255,))
    return canvas.resize((size, size), Image.LANCZOS)


def _text_width(font, word, tracking_px):
    return sum(font.getlength(ch) for ch in word) + tracking_px * (len(word) - 1)


def draw_word(word, target_width, tracking_em=0.01, fill=WHITE + (255,),
              bold=True):
    """Baked wordmark image fitted to target_width, positive tracking
    separates glyph pairs (notably f|I) at small sizes."""
    size = max(10, int(target_width * 0.45))
    font = None
    tracking_px = 0.0
    while size > 8:
        font = load_font(size, bold=bold)
        tracking_px = tracking_em * size
        if _text_width(font, word, tracking_px) <= target_width:
            break
        size = max(8, int(size * 0.95))
    pad = int(size * 0.25) + 4
    w = int(target_width) + pad * 2
    h = int(size * 1.8) + pad
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    x = float(pad)
    y = int(size * 0.35)
    for ch in word:
        d.text((x, y), ch, font=font, fill=fill, anchor="la")
        x += font.getlength(ch) + tracking_px
    bbox = img.getchannel("A").getbbox()
    if bbox:
        img = img.crop(bbox)
    return img, font, tracking_px


# --- lockup layout (optical sizing per canvas size) ----------------------
LOCKUP_PARAMS = {
    # size: tile_frac, gap/tile, word_w/canvas, diamond_frac, dot/tile,
    #       tracking_em, subtitle?, diamond corner cut
    # v2: v1 overflowed the 512 square (tile_y=1, no clearspace).
    # Totals now target <=88% of canvas height.
    512: dict(tile=0.531, gap=0.140, word=0.645, diamond=0.315, dot=0.200,
              track=0.006, subtitle=True, cut=0.065),
    256: dict(tile=0.578, gap=0.155, word=0.680, diamond=0.320, dot=0.210,
              track=0.010, subtitle=False, cut=0.070),
    128: dict(tile=0.586, gap=0.170, word=0.700, diamond=0.335, dot=0.230,
              track=0.035, subtitle=False, cut=0.085),
    64:  dict(tile=0.578, gap=0.160, word=0.780, diamond=0.350, dot=0.260,
             track=0.055, subtitle=False, cut=0.100),
    32:  dict(tile=0.900, gap=0.0, word=0.0, diamond=0.350, dot=0.270,
             track=0.0, subtitle=False, cut=0.100),  # tile-only variant
}


def _tile_shadow(canvas_w, canvas_h, box, blur, alpha=95):
    layer = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x0, y0, x1, y1 = box
    r = int((x1 - x0) * 0.24)
    d.rounded_rectangle([x0, y0, x1, y1], radius=r, fill=(6, 8, 30, alpha))
    return layer.filter(ImageFilter.GaussianBlur(radius=blur))


def draw_lockup(size):
    p = LOCKUP_PARAMS[size]
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    tile_s = int(size * p["tile"])
    tile = tile_image(tile_s, p["diamond"], p["dot"], diamond_cut=p["cut"])
    has_word = p["word"] > 0
    word_img = font = None
    tracking_px = 0.0
    if has_word:
        word_img, font, tracking_px = draw_word(
            "SofIA", int(size * p["word"]), p["track"])
    sub_img = None
    if p["subtitle"]:
        sub_img, _, _ = draw_word(
            "sistema operativo", int(size * 0.62), tracking_em=0.16,
            fill=SUBTLE + (255,), bold=False)
    gap = int(tile_s * p["gap"])
    total_h = tile_s
    if word_img is not None:
        total_h += gap + word_img.height
    if sub_img is not None:
        total_h += int(tile_s * 0.07) + sub_img.height
    # optical centre: 1% of canvas above geometric centre
    top = max(0, (size - total_h) // 2 - size // 100)
    tx = (size - tile_s) // 2
    if size >= 128:  # soft lift shadow (never at 32/64: muddies edges)
        sh = _tile_shadow(size, size,
                          (tx, top + int(tile_s * 0.045),
                           tx + tile_s, top + int(tile_s * 0.045) + tile_s),
                          blur=max(2.0, tile_s * 0.055))
        canvas = Image.alpha_composite(canvas, sh)
    canvas.alpha_composite(tile, (tx, top))
    y = top + tile_s
    if word_img is not None:
        y += gap
        canvas.alpha_composite(word_img, ((size - word_img.width) // 2, y))
        y += word_img.height
    if sub_img is not None:
        y += int(tile_s * 0.07)
        canvas.alpha_composite(sub_img, ((size - sub_img.width) // 2, y))
    layout = dict(tile_s=tile_s, tile_x=tx, tile_y=top,
                  word_y=(top + tile_s + gap) if word_img is not None else None,
                  word_font_size=(font.size if font is not None else None),
                  word_tracking_px=tracking_px,
                  sub_y=y if sub_img is not None else None)
    return canvas, layout


def draw_on_dark_disc(size=512):
    """Lockup on a dark disc: hero artwork for photo/light SDDM bgs."""
    p = LOCKUP_PARAMS[512]
    lock, _ = draw_lockup(512)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ss = 2
    s = size * ss
    disc = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    grad = v_gradient(s, s, [(0.0, (35, 42, 94)), (1.0, (18, 21, 47))]).convert("RGBA")
    mask = Image.new("L", (s, s), 0)
    d = ImageDraw.Draw(mask)
    m = int(s * 0.02)
    d.ellipse([m, m, s - m, s - m], fill=255)
    disc = Image.composite(grad, disc, mask)
    dd = ImageDraw.Draw(disc)
    dd.ellipse([m + 2, m + 2, s - m - 2, s - m - 2],
               outline=(255, 255, 255, 52), width=max(2, int(s * 0.006)))
    disc = disc.resize((size, size), Image.LANCZOS)
    canvas.alpha_composite(disc, (0, 0))
    inner = int(size * 0.80)
    lock_small = lock.resize((inner, inner), Image.LANCZOS)
    canvas.alpha_composite(lock_small, ((size - inner) // 2,
                                        (size - inner) // 2))
    return canvas


# --- Plymouth (EXISTING canvas 1600x900, tile centre preserved) ----------
PLYMOUTH_W, PLYMOUTH_H = 1600, 900
PLYMOUTH_TILE = 420
PLYMOUTH_TILE_CX = PLYMOUTH_W // 2            # 800  (0.5)
PLYMOUTH_TILE_CY = int(0.275 * PLYMOUTH_H)    # 247  (shipped centre)


def draw_plymouth():
    canvas = Image.new("RGBA", (PLYMOUTH_W, PLYMOUTH_H), (0, 0, 0, 0))
    tile = tile_image(PLYMOUTH_TILE, 0.315, 0.200, diamond_cut=0.065)
    tx = PLYMOUTH_TILE_CX - PLYMOUTH_TILE // 2
    ty = PLYMOUTH_TILE_CY - PLYMOUTH_TILE // 2
    sh = _tile_shadow(PLYMOUTH_W, PLYMOUTH_H,
                      (tx, ty + int(PLYMOUTH_TILE * 0.045),
                       tx + PLYMOUTH_TILE,
                       ty + int(PLYMOUTH_TILE * 0.045) + PLYMOUTH_TILE),
                      blur=20.0, alpha=100)
    canvas = Image.alpha_composite(canvas, sh)
    canvas.alpha_composite(tile, (tx, ty))
    word_img, _, _ = draw_word("SofIA", 440, tracking_em=0.008)
    wy = ty + PLYMOUTH_TILE + int(PLYMOUTH_TILE * 0.14)
    canvas.alpha_composite(word_img, ((PLYMOUTH_W - word_img.width) // 2, wy))
    return canvas  # no subtitle, no Title= anywhere


# --- GRUB splash proposal (640x480, same scene recipe as shipped) -------
GRUB_W, GRUB_H = 640, 480
GRUB_TILE = 140
# Centre fraction (0.5, 0.208): raised from the shipped (0.5, 0.275)
# so tile + wordmark END above the boot_menu zone (theme.txt top
# 52% = y249.6; theme.txt itself is unchanged in this proposal).
# v3 (tile 148 @ y128, 340px wordmark at y212) struck through the
# menu zone - the shipped splash has the same overlap flaw.
GRUB_TILE_CX, GRUB_TILE_CY = 320, 100


def grub_wordmark_strip():
    """Transparent strip for embedding in splash.svg (proven pattern:
    build-host fonts cannot be assumed by rsvg-convert, so the text
    travels as pixels). 2x render, SofIA only, no subtitle."""
    word_img, _, _ = draw_word("SofIA", 760, tracking_em=0.010)
    canvas = Image.new("RGBA", (880, 300), (0, 0, 0, 0))
    canvas.alpha_composite(word_img,
                           ((880 - word_img.width) // 2,
                            (300 - word_img.height) // 2))
    return canvas


def grub_wordmark_placement(strip):
    """Fit the strip's wordmark between tile bottom (+14px gap) and
    y=246 (above boot_menu top 249.6). Shrinks the wordmark until it
    fits, so a fallback font with different metrics still fits."""
    bbox = strip.getchannel("A").getbbox()
    bw = bbox[2] - bbox[0]
    bh = bbox[3] - bbox[1]
    tile_bottom = GRUB_TILE_CY + GRUB_TILE // 2
    # Gap 14 -> 4 (wordmark nudged UP 10px, 2026-12-12 GRUB overlap
    # fix): letters must clear the boot_menu highlight at top 52%.
    word_top = tile_bottom + 4
    word_w = 236
    scale = word_w / float(bw)
    while word_top + bh * scale > 246 and word_w > 80:
        word_w -= 4
        scale = word_w / float(bw)
    disp_w = int(round(strip.width * scale))
    disp_h = int(round(strip.height * scale))
    return dict(word_w=word_w, word_h=bh * scale, word_top=word_top,
                word_bottom=word_top + bh * scale,
                strip_x=(GRUB_W - disp_w) // 2,
                strip_y=int(round(word_top - bbox[1] * scale)),
                strip_w=disp_w, strip_h=disp_h)


def _grub_bg_and_dots():
    ss = 2
    grad = v_gradient(GRUB_W * ss, GRUB_H * ss,
                      [(0.0, BG_TOP), (1.0, BG_BOT)]).convert("RGBA")
    overlay = Image.new("RGBA", grad.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)
    for (fx, fy, r, col) in [
            (0.16, 0.30, 0.20, (190, 180, 255, 26)),
            (0.80, 0.68, 0.23, (170, 150, 255, 20))]:
        cx, cy, rr = fx * GRUB_W * ss, fy * GRUB_H * ss, r * min(GRUB_W, GRUB_H) * ss
        d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=col)
    overlay = overlay.filter(ImageFilter.GaussianBlur(radius=30 * ss))
    out = Image.alpha_composite(grad, overlay)
    d = ImageDraw.Draw(out)
    rng = random.Random(20261210)  # same seed/recipe as shipped splash
    dots = []
    for _ in range(42):
        x = rng.randint(8, 632) * ss
        y = rng.randint(8, 472) * ss
        r = rng.choice([1, 1, 2]) * ss
        a = rng.randint(64, 191)
        dots.append((x, y, r, a))
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, a))
    return out, dots


def draw_grub_preview():
    scene, _ = _grub_bg_and_dots()
    tile = tile_image(GRUB_TILE, 0.315, 0.200, diamond_cut=0.070)
    tile2x = tile.resize((GRUB_TILE * 2, GRUB_TILE * 2), Image.LANCZOS)
    scene.alpha_composite(tile2x, ((GRUB_TILE_CX - GRUB_TILE // 2) * 2,
                                   (GRUB_TILE_CY - GRUB_TILE // 2) * 2))
    strip = grub_wordmark_strip()
    pl = grub_wordmark_placement(strip)
    print("grub wordmark placement:", pl)
    strip_small = strip.resize((pl["strip_w"] * 2, pl["strip_h"] * 2),
                                Image.LANCZOS)
    scene.alpha_composite(strip_small, (pl["strip_x"] * 2, pl["strip_y"] * 2))
    return scene.resize((GRUB_W, GRUB_H), Image.LANCZOS)


def write_grub_svg(strip_png_bytes, strip_img):
    b64 = base64.b64encode(strip_png_bytes).decode("ascii")
    _, dots = _grub_bg_and_dots()
    dot_lines = "\n  ".join(
        '<circle cx="%d" cy="%d" r="%d" style="fill:#ffffff;fill-opacity:%.2f"/>'
        % (x // 2, y // 2, max(1, r // 2), a / 255.0) for (x, y, r, a) in dots)
    tx = GRUB_TILE_CX - GRUB_TILE // 2
    ty = GRUB_TILE_CY - GRUB_TILE // 2
    hd = GRUB_TILE * 0.315
    dia_pts = rounded_diamond(GRUB_TILE_CX, GRUB_TILE_CY, hd, cut_frac=0.070)
    dia = " ".join("%.1f,%.1f" % (x, y) for (x, y) in dia_pts)
    pl = grub_wordmark_placement(strip_img)
    print("grub svg wordmark placement:", pl)
    tw, th = pl["strip_w"], pl["strip_h"]
    wx, wy = pl["strip_x"], pl["strip_y"]
    svg = """<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<!-- SofIA GRUB splash PROPOSAL (access redesign, staging only).
     640x480, same deep gradient scene + seeded dots as shipped.
     Tile enlarged 132 -> 140px at centre (320,100); wordmark strip
     (baked PNG pixels, base64 - no build-host font dependency for
     rsvg-convert) ends above the boot_menu zone (top 52pct = y249.6);
     tile centre raised to (320,100) to make that room.
     No subtitle: boot menu owns the lower half. Generated by
     gen_access_logo.py - do not edit by hand. -->
<svg version="1.1" id="sofia-splash-access" height="480" width="640"
     viewBox="0 0 640 480" xmlns="http://www.w3.org/2000/svg"
     xmlns:xlink="http://www.w3.org/1999/xlink">
  <defs id="defs1">
    <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
      <stop id="stop1" style="stop-color:#1E1B5A;stop-opacity:1" offset="0"/>
      <stop id="stop2" style="stop-color:#573BB3;stop-opacity:1" offset="1"/>
    </linearGradient>
    <linearGradient id="tilegrad" x1="0" y1="0" x2="0" y2="1">
      <stop id="tstop1" style="stop-color:#388CF8;stop-opacity:1" offset="0"/>
      <stop id="tstop2" style="stop-color:#7A3FF2;stop-opacity:1" offset="0.52"/>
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
  <rect id="tile" x="%d" y="%d" width="%d" height="%d" rx="%.0f" style="fill:url(#tilegrad)"/>
  <polygon id="diamond" points="%s" style="fill:#ffffff"/>
  <circle id="diamond-dot" cx="%d" cy="%d" r="%.1f" style="fill:#388CF8"/>
  <image id="wordmark" x="%d" y="%d" width="%d" height="%d"
         href="data:image/png;base64,%s"
         xlink:href="data:image/png;base64,%s"/>
</svg>
""" % (dot_lines, tx, ty, GRUB_TILE, GRUB_TILE, GRUB_TILE * 0.24,
       dia, GRUB_TILE_CX, GRUB_TILE_CY, GRUB_TILE * 0.10,
       wx, wy, tw, th, b64, b64)
    path = os.path.join(OUT, "grub-splash-access.svg")
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(svg)
    print("wrote %s (%d bytes)" % (path, os.path.getsize(path)))


# --- SVG master ------------------------------------------------------------
def write_svg_master(layout512):
    tile_s = layout512["tile_s"]
    tx, ty = layout512["tile_x"], layout512["tile_y"]
    cx = cy = 256.0
    tcx, tcy = tx + tile_s / 2.0, ty + tile_s / 2.0
    hd = tile_s * LOCKUP_PARAMS[512]["diamond"]
    dia_pts = rounded_diamond(tcx, tcy, hd, cut_frac=LOCKUP_PARAMS[512]["cut"])
    dia = " ".join("%.1f,%.1f" % (x, y) for (x, y) in dia_pts)
    word_y_top = layout512["word_y"]
    font_size = layout512["word_font_size"] or 96
    # PIL anchor 'la': baseline approx = top + ascent. SVG text y is the
    # baseline; approximate with font ascent ~0.8*size from the cropped top.
    word_baseline = int(word_y_top + font_size * 0.82)
    sub_baseline = int((layout512["sub_y"] or 430) + 26 * 0.82)
    svg = """<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<!-- SofIA OS-access master (staging proposal, gen_access_logo.py).
     Classic mark: gradient squircle tile (#388CF8 -> #7A3FF2 ->
     #FF5F9E), white rounded diamond, #388CF8 centre dot, baked-style
     wordmark "SofIA" (IA capitals). NO star/sparkle, no subtitle in
     boot sizes; the subtitle group below belongs ONLY to the 512px
     hero lockup (SDDM large) - omit it in Plymouth/GRUB/<256px.
     FONT NOTE: the <text> wordmark depends on viewer fonts
     (Segoe UI Bold preferred, then DejaVu Sans Bold / Noto Sans Bold /
     Cantarell Bold). The shipped raster PNGs are authoritative: they
     bake the wordmark to pixels at supported sizes, exactly like the
     current GRUB/Plymouth pipeline, so boot hosts need no font.
     Clearspace: 0.25 x tile on all sides. Minimum sizes: lockup
     64px wide (comfortable >=128px), tile-only 24px. -->
<svg version="1.1" id="sofia-access" width="512" height="512"
     viewBox="0 0 512 512" xmlns="http://www.w3.org/2000/svg">
  <defs id="defs-access">
    <linearGradient id="tilegrad" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" style="stop-color:#388CF8;stop-opacity:1"/>
      <stop offset="0.52" style="stop-color:#7A3FF2;stop-opacity:1"/>
      <stop offset="1" style="stop-color:#FF5F9E;stop-opacity:1"/>
    </linearGradient>
  </defs>
  <g id="tile">
    <rect x="%d" y="%d" width="%d" height="%d" rx="%.0f"
          style="fill:url(#tilegrad)"/>
    <polygon id="diamond" points="%s" style="fill:#ffffff"/>
    <circle id="diamond-dot" cx="%.1f" cy="%.1f" r="%.1f"
            style="fill:#388CF8"/>
  </g>
  <g id="wordmark">
    <text x="256" y="%d" text-anchor="middle"
          font-family="'Segoe UI','DejaVu Sans','Noto Sans',Cantarell,sans-serif"
          font-size="%d" font-weight="700" letter-spacing="%.1f"
          fill="#ffffff">SofIA</text>
  </g>
  <g id="subtitle-512-only">
    <text x="256" y="%d" text-anchor="middle"
          font-family="'Segoe UI','DejaVu Sans','Noto Sans',Cantarell,sans-serif"
          font-size="26" font-weight="400" letter-spacing="4"
          fill="#E6E9FF">sistema operativo</text>
  </g>
</svg>
""" % (tx, ty, tile_s, tile_s, tile_s * 0.24, dia, tcx, tcy,
       tile_s * LOCKUP_PARAMS[512]["dot"] / 2.0,
       word_baseline, font_size,
       (layout512["word_tracking_px"] or 0.0), sub_baseline)
    path = os.path.join(OUT, "logo-access.svg")
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(svg)
    print("wrote %s (%d bytes)" % (path, os.path.getsize(path)))


def save(img, name):
    path = os.path.join(OUT, name)
    img.save(path, optimize=True)
    print("wrote %s (%dx%d, %d bytes)" % (path, img.size[0], img.size[1],
                                          os.path.getsize(path)))
    return path


def contact_sheet(lockups):
    """All lockup sizes at ACTUAL pixel size on the Plymouth dark
    gradient, plus a 4x nearest-neighbour enlargement of the 32px
    tile so its edges can be inspected (labelled as enlargement)."""
    # v3 layout: v2 canvas (1240x1240) overflowed - the 32px row was
    # drawn off-canvas and the 512px label hid behind the right panel.
    # Left bands are 600 wide, labels sit in the gutter (x652..900),
    # right column starts at x920; canvas height fits every row.
    W, H = 1360, 1340
    bg = v_gradient(W, H, [(0.0, (20, 23, 53)), (1.0, BG_BOT)]).convert("RGBA")
    d = ImageDraw.Draw(bg)
    title_f = load_font(30, bold=True)
    label_f = load_font(21, bold=True)
    small_f = load_font(17, bold=False)
    d.text((36, 26), "SofIA access logo — actual pixel sizes on dark bg",
           font=title_f, fill=(255, 255, 255, 255))
    d.text((36, 64), "Lockup column = shipped asset at 1:1. "
                     "Right column enlarges ONLY the 32px tile for inspection.",
           font=small_f, fill=(201, 212, 255, 255))
    y = 108
    band_w = 600
    for size in (512, 256, 128, 64, 32):
        img = lockups[size]
        bh = size + 22
        d.rounded_rectangle([36, y, 36 + band_w, y + bh], radius=14,
                            fill=(16, 19, 47, 255),
                            outline=(59, 70, 110, 255), width=1)
        bg.alpha_composite(img, (36 + (band_w - img.width) // 2, y + 11))
        d.text((652, y + bh // 2 - 26), "%dpx" % size, font=label_f,
               fill=(255, 255, 255, 255))
        note_lines = ["tile-only", "(minimum-size rule)"] if size == 32 else \
            (["tile + SofIA", "+ subtitle"] if size == 512
             else ["tile + SofIA"])
        for i, line in enumerate(note_lines):
            d.text((652, y + bh // 2 + 2 + i * 22), line, font=small_f,
                   fill=(201, 212, 255, 255))
        y += bh + 14
    # right column: tile-only 512 asset + 32 enlarged x4 nearest
    rx = 920
    ry = 108
    tile512 = tile_image(512, 0.350, 0.270, diamond_cut=0.100)
    d.text((rx, ry - 2), "Tile glyph (supplementary)", font=label_f,
           fill=(255, 255, 255, 255))
    ry += 36
    panel_w = 404
    d.rounded_rectangle([rx, ry, rx + panel_w, ry + panel_w], radius=14,
                        fill=(16, 19, 47, 255), outline=(59, 70, 110, 255),
                        width=1)
    bg.alpha_composite(tile512.resize((380, 380), Image.LANCZOS),
                       (rx + 12, ry + 12))
    ry += panel_w + 18
    d.text((rx, ry), "32px asset enlarged x4", font=label_f,
           fill=(255, 255, 255, 255))
    d.text((rx, ry + 28), "(nearest-neighbour)", font=small_f,
           fill=(201, 212, 255, 255))
    ry += 62
    big32 = lockups[32].resize((128, 128), Image.NEAREST)
    d.rounded_rectangle([rx, ry, rx + panel_w, ry + 160], radius=14,
                        fill=(16, 19, 47, 255), outline=(59, 70, 110, 255),
                        width=1)
    bg.alpha_composite(big32, (rx + 16, ry + 16))
    d.text((rx + 164, ry + 44), "actual size is the\n32px square in the\n"
                                "left column", font=small_f,
           fill=(201, 212, 255, 255))
    return bg.convert("RGB")


def main():
    lockups = {}
    layout512 = None
    for size in (512, 256, 128, 64, 32):
        img, layout = draw_lockup(size)
        lockups[size] = img
        print("lockup %d alpha-bbox %s layout %s"
              % (size, img.getchannel("A").getbbox(), layout))
        if size == 512:
            layout512 = layout
        save(img, "logo-access-%d.png" % size)
    save(tile_image(512, LOCKUP_PARAMS[32]["diamond"],
                    LOCKUP_PARAMS[32]["dot"],
                    diamond_cut=LOCKUP_PARAMS[32]["cut"]),
         "logo-tile-512.png")
    save(draw_on_dark_disc(512), "logo-access-on-dark-512.png")
    save(draw_plymouth(), "plymouth-watermark-access.png")
    save(contact_sheet(lockups), "contact-sheet-access.png")
    write_svg_master(layout512)
    # GRUB proposal: preview + strip + svg with embedded strip
    save(draw_grub_preview(), "grub-splash-access.png")
    strip = grub_wordmark_strip()
    save(strip, "grub-wordmark-strip-access.png")
    buf = io.BytesIO()
    strip.save(buf, format="PNG", optimize=True)
    write_grub_svg(buf.getvalue(), strip)
    print("fonts used:", _CHOSEN)
    print("layout512:", layout512)


if __name__ == "__main__":
    main()
