#!/usr/bin/env python3
"""Builds the Play Store phone screenshots from the rendered app screens.

1. cd apps/flutter && SHOTS_DIR=/tmp/shots flutter test test/store_shots_test.dart
2. python3 tool/store_screenshots.py /tmp/shots

Writes docs/play-store/Screenshot-N.png and the fastlane copies (1080x1920).
Needs Pillow.
"""
import shutil
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FONT = ROOT / "apps/flutter/assets/fonts/SchibstedGrotesk.ttf"
OUT = ROOT / "docs/play-store"
FASTLANE = (
    ROOT / "apps/flutter/android/fastlane/metadata/android/en-IN/images/phoneScreenshots"
)

W, H = 1080, 1920
BG = (23, 24, 26)
GLOW = (52, 86, 160)

SHOTS = [
    ("home", "Everything at a glance", "Downloads, what's playing and what airs next."),
    ("queue", "Watch the queue move", "Live progress across Sonarr, Radarr, Lidarr and your clients."),
    ("library", "Your whole library", "Browse shows, movies and music in one place."),
    ("calendar", "Never miss a release", "Upcoming episodes and movies on one calendar."),
    ("detail", "Every detail, one tap", "Seasons, episodes and files for each title."),
    ("remote", "Control playback", "Pause, seek and switch audio on your Jellyfin clients."),
    ("requests", "Approve requests", "Say yes or no to Jellyseerr requests on the go."),
]


def font(size, weight):
    f = ImageFont.truetype(str(FONT), size)
    f.set_variation_by_name(weight)
    return f


def wrap(draw, text, f, width):
    lines, line = [], ""
    for word in text.split():
        test = f"{line} {word}".strip()
        if draw.textlength(test, font=f) <= width:
            line = test
        else:
            lines.append(line)
            line = word
    return lines + [line]


def background():
    img = Image.new("RGB", (W, H), BG)
    glow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(glow).ellipse((-200, 700, W + 200, H + 500), fill=120)
    glow = glow.filter(ImageFilter.GaussianBlur(260))
    img.paste(Image.new("RGB", (W, H), GLOW), (0, 0), glow)
    return img


def compose(screen, title, subtitle):
    img = background()
    draw = ImageDraw.Draw(img)
    y = 110
    for line in wrap(draw, title, font(68, b"Bold"), W - 140):
        draw.text((W / 2, y), line, font=font(68, b"Bold"), fill=(245, 246, 248), anchor="mt")
        y += 82
    y += 14
    for line in wrap(draw, subtitle, font(36, b"Regular"), W - 180):
        draw.text((W / 2, y), line, font=font(36, b"Regular"), fill=(160, 166, 178), anchor="mt")
        y += 48

    # Phone: the real screen in a plain rounded frame, cut off by the bottom edge.
    top = max(y + 60, 400)
    sw = 700
    sh = round(screen.height * sw / screen.width)
    screen = screen.convert("RGB").resize((sw, sh), Image.LANCZOS)
    bezel, radius = 14, 56
    x0 = (W - sw) // 2 - bezel
    frame = (x0, top, x0 + sw + 2 * bezel, top + sh + 2 * bezel)
    shadow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle(frame, radius + bezel, fill=160)
    img.paste((0, 0, 0), (0, 0), shadow.filter(ImageFilter.GaussianBlur(40)))
    draw.rounded_rectangle(frame, radius + bezel, fill=(10, 11, 13), outline=(58, 62, 72), width=3)
    mask = Image.new("L", screen.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw - 1, sh - 1), radius, fill=255)
    img.paste(screen, (x0 + bezel, top + bezel), mask)
    return img


def main():
    shots = Path(sys.argv[1])
    FASTLANE.mkdir(parents=True, exist_ok=True)
    for old in list(OUT.glob("Screenshot-*.png")) + list(FASTLANE.glob("*.png")):
        old.unlink()
    for i, (name, title, subtitle) in enumerate(SHOTS, 1):
        out = OUT / f"Screenshot-{i}.png"
        compose(Image.open(shots / f"store-{name}.png"), title, subtitle).save(out, optimize=True)
        shutil.copy(out, FASTLANE / f"{i}_en-IN.png")
        print(out.relative_to(ROOT))


if __name__ == "__main__":
    main()
