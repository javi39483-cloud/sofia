#!/usr/bin/env python3
"""Generate the builtin SofIA theme wallpapers deterministically (PIL).

Same family as gen_access_logo.py / make_sofia_assets.py: vertical
gradient from the theme shelfStops, darkened toward the bottom so
white labels keep contrast under the shell scrim. Writes
config/includes.chroot/usr/share/sofia/themes/<id>/wallpaper.jpg for
every builtin theme listed in THEMES below (manifests live next to
the images; this script does not touch them).

Run from build/ root:  python3 tools/make_theme_wallpapers.py
Output is byte-deterministic for a given Pillow version.
"""
import json
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__))))
from PIL import Image, ImageDraw  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
THEMES_DIR = os.path.join(
    ROOT, "config/includes.chroot/usr/share/sofia/themes")
W, H = 1920, 1080


def hexrgb(s):
    return tuple(int(s[i:i + 2], 16) for i in (1, 3, 5))


def gradient(stops, w=W, h=H):
    cols = [hexrgb(s) for s in stops]
    img = Image.new("RGB", (w, h))
    dr = ImageDraw.Draw(img)
    for y in range(h):
        t = y / float(h - 1)
        if t < 0.5:
            a, b, u = cols[0], cols[1], t * 2.0
        else:
            a, b, u = cols[1], cols[2], (t - 0.5) * 2.0
        # darken toward the bottom 35% for label contrast
        dim = 1.0
        if t > 0.65:
            dim = 1.0 - 0.35 * (t - 0.65) / 0.35
        dr.line([(0, y), (w, y)],
                fill=tuple(int((a[i] + (b[i] - a[i]) * u) * dim)
                           for i in range(3)))
    return img


def main():
    ids = []
    if not os.path.isdir(THEMES_DIR):
        print("missing themes dir: %s" % THEMES_DIR, file=sys.stderr)
        return 1
    for tid in sorted(os.listdir(THEMES_DIR)):
        mpath = os.path.join(THEMES_DIR, tid, "manifest.json")
        if not os.path.isfile(mpath):
            continue
        with open(mpath, encoding="utf-8") as f:
            m = json.load(f)
        stops = m.get("shelfStops") or []
        if len(stops) != 3:
            print("skip %s: shelfStops != 3" % tid, file=sys.stderr)
            continue
        out = os.path.join(THEMES_DIR, tid, "wallpaper.jpg")
        gradient(stops).save(out, "JPEG", quality=84, optimize=True)
        print("wrote %s (%d bytes)" % (out, os.path.getsize(out)))
        ids.append(tid)
    print("themes: %s" % ", ".join(ids))
    return 0


if __name__ == "__main__":
    sys.exit(main())
