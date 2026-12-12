#!/usr/bin/env python3
"""Generate Sofia visual assets procedurally (pure stdlib, no PIL).

Outputs (relative to build/ root = parent of tools/):
  config/includes.chroot/usr/share/plymouth/themes/sofia/watermark.png
  config/includes.chroot/usr/share/plymouth/themes/sofia/sofia-logo.png  (same)
  config/includes.chroot/usr/share/plymouth/themes/sofia/background.png  1920x1080
  config/includes.chroot/usr/share/wallpapers/sofia/contents/images/1920x1080.png

Copyright-free: gradient + geometric mountains/sun/stars drawn here,
Sofia wordmark from a 5x7 bitmap font defined below. No brand assets.
"""
import os, struct, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def chunk(typ, payload):
    return (struct.pack(">I", len(payload)) + typ + payload
            + struct.pack(">I", zlib.crc32(typ + payload) & 0xFFFFFFFF))


def write_png(path, w, h, rows_rgba_or_rgb):
    """rows: list of bytearray scanlines WITHOUT filter byte."""
    raw = b"".join(b"\x00" + bytes(r) for r in rows_rgba_or_rgb)
    ct = 6 if len(rows_rgba_or_rgb[0]) == w * 4 else 2
    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, ct, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 9))
           + chunk(b"IEND", b""))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)
    print("wrote %s (%dx%d, %d bytes)" % (path, w, h, len(png)))


def lerp(a, b, t):
    return a + (b - a) * t


def lerp3(c1, c2, t):
    return (lerp(c1[0], c2[0], t), lerp(c1[1], c2[1], t), lerp(c1[2], c2[2], t))


# ---------------- wallpaper / boot background (1920x1080 RGB) ----------------
def gradient_scene(w=1920, h=1080):
    # multi-stop vertical gradient: deep blue -> violet -> warm horizon
    stops = [(0.0, (27, 58, 143)), (0.45, (106, 79, 216)),
             (0.72, (190, 80, 200)), (1.0, (255, 138, 89))]
    def grad(t):
        for i in range(len(stops) - 1):
            t0, c0 = stops[i]
            t1, c1 = stops[i + 1]
            if t0 <= t <= t1:
                return lerp3(c0, c1, (t - t0) / max(t1 - t0, 1e-9))
        return stops[-1][1]

    # mountain ridges: (base_y, peaks[(x,y)...], color)
    def ridge(peaks, w):
        out = []
        for x in range(w):
            for i in range(len(peaks) - 1):
                x0, y0 = peaks[i]; x1, y1 = peaks[i + 1]
                if x0 <= x <= x1:
                    out.append(lerp(y0, y1, (x - x0) / max(x1 - x0, 1)))
                    break
            else:
                out.append(peaks[-1][1])
        return out
    layers = [
        (ridge([(0, 700), (300, 560), (640, 690), (960, 540), (1300, 680),
                (1620, 580), (1920, 700)], w), (88, 62, 160)),
        (ridge([(0, 820), (260, 660), (560, 810), (900, 640), (1240, 800),
                (1560, 680), (1920, 830)], w), (54, 40, 110)),
        (ridge([(0, 950), (340, 790), (700, 940), (1080, 770), (1440, 930),
                (1920, 960)], w), (32, 24, 76)),
    ]
    sun_x, sun_y, sun_r = 1380, 600, 130
    rows = []
    for y in range(h):
        base = grad(y / float(h - 1))
        row = bytearray(w * 3)
        r0, r1, r2 = layers[0][0][0], None, None  # placeholder replaced below
        for x in range(w):
            c = base
            d2 = (x - sun_x) ** 2 + (y - sun_y) ** 2
            if d2 < (sun_r * 3) ** 2:
                d = d2 ** 0.5
                if d < sun_r:
                    c = (255, 214, 150)
                else:
                    t = 1.0 - (d - sun_r) / (sun_r * 2)
                    c = lerp3(c, (255, 190, 120), max(t, 0.0) * 0.55)
            # stars in upper sky (deterministic hash)
            if y < 380 and ((x * 2654435761) ^ (y * 40503)) % 977 == 0:
                c = (255, 255, 255)
            for rg, col in layers:
                if y >= rg[x]:
                    c = col
            i = x * 3
            row[i] = int(c[0]); row[i + 1] = int(c[1]); row[i + 2] = int(c[2])
        rows.append(row)
    return rows


# ---------------- Sofia logo (512x512 RGBA, transparent) ----------------
GLYPHS = {
    'S': ["01110", "10001", "10000", "01110", "00001", "10001", "01110"],
    'o': ["00000", "00000", "01110", "10001", "10001", "10001", "01110"],
    'f': ["00110", "01100", "01000", "11100", "01000", "01000", "01000"],
    'i': ["00100", "00000", "01100", "00100", "00100", "00100", "01110"],
    'a': ["00000", "00000", "01110", "00001", "01111", "10001", "01111"],
}


def in_poly(px, py, verts):
    inside = False
    n = len(verts)
    for i in range(n):
        x1, y1 = verts[i]; x2, y2 = verts[(i + 1) % n]
        if (y1 > py) != (y2 > py):
            xint = x1 + (py - y1) * (x2 - x1) / max(y2 - y1, 1e-9)
            if px < xint:
                inside = not inside
    return inside


def logo(w=512, h=512):
    buf = bytearray(w * h * 4)  # transparent
    def setpx(x, y, c):
        if 0 <= x < w and 0 <= y < h:
            i = (y * w + x) * 4
            buf[i:i + 4] = bytes(c)
    # squircle mark, centered (256,185), 250x250, radius 56
    cx, cy, s, rad = 256, 185, 125, 56
    top_c, mid_c, bot_c = (53, 196, 255), (122, 63, 242), (255, 95, 158)
    for y in range(cy - s - 4, cy + s + 4):
        for x in range(cx - s - 4, cx + s + 4):
            dx = abs(x - cx); dy = abs(y - cy)
            qx = max(dx - (s - rad), 0); qy = max(dy - (s - rad), 0)
            if qx * qx + qy * qy <= rad * rad or (dx <= s - rad and dy <= s) or (dy <= s - rad and dx <= s):
                t = (y - (cy - s)) / float(2 * s)
                c = lerp3(top_c, mid_c, t * 2) if t < 0.5 else lerp3(mid_c, bot_c, (t - 0.5) * 2)
                setpx(x, y, (int(c[0]), int(c[1]), int(c[2]), 255))
    # white 4-point sparkle star = union of vertical + horizontal diamonds
    for y in range(cy - 80, cy + 80):
        for x in range(cx - 80, cx + 80):
            dx = abs(x - cx); dy = abs(y - cy)
            if dx / 24.0 + dy / 80.0 < 1.0 or dx / 80.0 + dy / 24.0 < 1.0:
                setpx(x, y, (255, 255, 255, 255))
    for y in range(cy + 52, cy + 78):
        for x in range(cx + 52, cx + 78):
            if (x - (cx + 65)) ** 2 + (y - (cy + 65)) ** 2 <= 13 ** 2:
                setpx(x, y, (255, 255, 255, 255))
    # "Sofia" text below, scale 9, white with dark soft shadow offset
    word = "Sofia"; scale = 9; spacing = 6
    tw = sum((5 * scale + spacing) for _ in word) - spacing
    tx0 = (w - tw) // 2; ty0 = 355
    for off, col in ((3, (20, 20, 60, 160)), (0, (255, 255, 255, 255))):
        penx = tx0 + off
        for ch in word:
            g = GLYPHS[ch]
            for gy, grow in enumerate(g):
                for gx, bit in enumerate(grow):
                    if bit == '1':
                        for yy in range(scale):
                            for xx in range(scale):
                                setpx(penx + gx * scale + xx, ty0 + off + gy * scale + yy, col)
            penx += 5 * scale + spacing
    rows = [buf[y * w * 4:(y + 1) * w * 4] for y in range(h)]
    return rows


def main():
    theme = os.path.join(ROOT, "config/includes.chroot/usr/share/plymouth/themes/sofia")
    wall = os.path.join(ROOT, "config/includes.chroot/usr/share/wallpapers/sofia/contents/images/1920x1080.png")
    print("scene..."); scene = gradient_scene()
    write_png(wall, 1920, 1080, scene)
    write_png(os.path.join(theme, "background.png"), 1920, 1080, scene)
    print("logo..."); lg = logo()
    write_png(os.path.join(theme, "watermark.png"), 512, 512, lg)
    write_png(os.path.join(theme, "sofia-logo.png"), 512, 512, lg)


if __name__ == "__main__":
    main()
