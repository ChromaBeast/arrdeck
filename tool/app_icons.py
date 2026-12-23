#!/usr/bin/env python3
"""Draws the app icon for every platform from the logo's three paths.

The same geometry as apps/flutter/lib/ui/brand.dart. Needs Pillow.
"""
from pathlib import Path

from PIL import Image, ImageDraw

APP = Path(__file__).resolve().parent.parent / "apps/flutter"

# (colour, path) on a 100 x 100 grid. L = line, C = cubic.
LAYERS = [
    ("#B4CCFF", "M24 17C24 11.5 27 10.5 31 13L59 29.6C66 33.8 65 35.5 58 35.5L28 35.5C25.5 35.5 24 34 24 31.5Z"),
    ("#6E9BFF", "M28 40L67 40C70 40 72 40.8 74.5 42.3L83 47.4C87 49.8 87 50.2 83 52.6L74.5 57.7C72 59.2 70 60 67 60L28 60C25.5 60 24 58.5 24 56L24 44C24 41.5 25.5 40 28 40Z"),
    ("#4666D6", "M28 64.5L58 64.5C65 64.5 66 66.2 59 70.4L31 87C27 89.5 24 88.5 24 83L24 68.5C24 66 25.5 64.5 28 64.5Z"),
]
TOP, BOTTOM = (0x1C, 0x22, 0x36), (0x0B, 0x0D, 0x12)
SS = 4  # supersampling


def points(d):
    out, i = [], 0
    tokens = d.replace("M", " M ").replace("L", " L ").replace("C", " C ").replace("Z", " ").split()
    cmd = None
    while i < len(tokens):
        if tokens[i] in "MLC":
            cmd, i = tokens[i], i + 1
        if cmd in "ML":
            out.append((float(tokens[i]), float(tokens[i + 1])))
            i += 2
        else:
            p0 = out[-1]
            p1, p2, p3 = [(float(tokens[i + k]), float(tokens[i + k + 1])) for k in (0, 2, 4)]
            for s in range(1, 25):
                t = s / 24
                u = 1 - t
                out.append(tuple(u**3 * p0[a] + 3 * u * u * t * p1[a] + 3 * u * t * t * p2[a] + t**3 * p3[a] for a in (0, 1)))
            i += 6
    return out


def mark(img, scale, dx=-0.02):
    """Draws the logo centred on img; scale is the grid's share of the width."""
    n = img.width
    side = n * scale
    x0 = (n - side) / 2 + n * dx
    y0 = (n - side) / 2
    draw = ImageDraw.Draw(img)
    for colour, d in LAYERS:
        draw.polygon([(x0 + x * side / 100, y0 + y * side / 100) for x, y in points(d)], fill=colour)


def tile(n):
    column = Image.new("RGB", (1, n))
    for y in range(n):
        t = y / max(1, n - 1)
        column.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))
    return column.resize((n, n))


def square(size, scale=0.72):
    n = size * SS
    img = tile(n)
    mark(img, scale)
    return img.resize((size, size), Image.LANCZOS)


def rounded(size, inset=0.0, radius=0.22, scale=0.72):
    n = size * SS
    body = round(n * (1 - 2 * inset))
    art = tile(body).convert("RGBA")
    mark(art, scale)
    mask = Image.new("L", (body, body), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, body - 1, body - 1), int(body * radius), fill=255)
    art.putalpha(mask)
    out = Image.new("RGBA", (n, n))
    out.paste(art, ((n - body) // 2,) * 2)
    return out.resize((size, size), Image.LANCZOS)


def resize_existing(folder, pattern, make):
    for path in sorted(folder.glob(pattern)):
        with Image.open(path) as old:
            size = old.width
        make(size).save(path)


def vector(name, colours, extra=""):
    # 108 dp canvas; the logo grid covers the middle 60%, nudged left.
    paths = "\n".join(
        f'        <path android:fillColor="{c}" android:pathData="{d}" />'
        for (_, d), c in zip(LAYERS, colours)
    )
    (APP / f"android/app/src/main/res/drawable/{name}.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    android:width="108dp" android:height="108dp"\n'
        '    android:viewportWidth="108" android:viewportHeight="108">\n'
        '    <group android:translateX="19.4" android:translateY="21.6"\n'
        '        android:scaleX="0.648" android:scaleY="0.648">\n'
        f"{paths}\n    </group>\n</vector>\n"
    )


def store_icon():
    # Play rounds the corners itself, so it gets the full square.
    for path in (
        APP.parent.parent / "docs/play-store/App-icon-512.png",
        APP / "android/fastlane/metadata/android/en-IN/images/icon.png",
    ):
        square(512).convert("RGBA").save(path)


def main():
    store_icon()
    rounded(1024).save(APP / "assets/brand/arrdeck-icon.png")
    res = APP / "android/app/src/main/res"
    for folder in res.glob("mipmap-*dpi"):
        resize_existing(folder, "ic_launcher*.png", rounded)
    vector("arrdeck_icon_foreground", [c for c, _ in LAYERS])
    vector("arrdeck_icon_monochrome", ["#FFFFFF"] * 3)
    resize_existing(APP / "ios/Runner/Assets.xcassets/AppIcon.appiconset", "*.png", square)
    resize_existing(APP / "macos/Runner/Assets.xcassets/AppIcon.appiconset", "*.png",
                    lambda s: rounded(s, inset=0.098))
    rounded(256).save(APP / "windows/runner/resources/app_icon.ico",
                      sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])


if __name__ == "__main__":
    main()
