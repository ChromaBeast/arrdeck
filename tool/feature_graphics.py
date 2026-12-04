#!/usr/bin/env python3
"""Builds the branded landscape graphics from the raw app screens.

Writes the 1024x500 Play feature graphic and a 1920x1080 showcase image
(used as the portfolio cover). Needs Pillow.
"""
import shutil
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent

# --- per-app settings -------------------------------------------------------
NAME = "ArrDeck"
TAGLINE = "Your self-hosted media stack, in one place."
FEATURE_TAGLINE = "Your self-hosted media\nstack, in one place."  # Play graphic, line breaks kept
ICON = ROOT / "apps/flutter/assets/brand/arrdeck-icon.png"
ICON_RADIUS = 0.22  # corner radius as a share of the icon size; 0 keeps it as is
TITLE_FONT = (ROOT / "apps/flutter/assets/fonts/SchibstedGrotesk.ttf", b"Bold")
BODY_FONT = (ROOT / "apps/flutter/assets/fonts/SchibstedGrotesk.ttf", b"Regular")
BG = (20, 21, 24)
GLOW = (64, 110, 220)
INK = (244, 245, 247)
MUTED = (160, 166, 178)
BEZEL = (30, 32, 36)
EDGE = (58, 61, 68)
# Raw screens: centre first, then left and right. The Play graphic uses the first two.
SCREENS = ["store-home", "store-queue", "store-detail"]
RAW = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/tmp/shots")
FEATURE_OUT = ROOT / "docs/play-store/Feature-graphic-1024x500.png"
SHOWCASE_OUT = ROOT / "docs/play-store/Showcase-1920x1080.png"
FASTLANE = ROOT / "apps/flutter/android/fastlane/metadata/android/en-IN/images"
# -----------------------------------------------------------------------------


def font(spec, size):
    path, weight = spec
    f = ImageFont.truetype(str(path), size)
    try:
        f.set_variation_by_name(weight)
    except OSError:
        pass  # static font files have no variations
    return f


def canvas(w, h, glows):
    img = Image.new("RGB", (w, h), BG)
    for box, strength, blur in glows:
        mask = Image.new("L", (w, h), 0)
        ImageDraw.Draw(mask).ellipse(box, fill=strength)
        img.paste(GLOW, (0, 0), mask.filter(ImageFilter.GaussianBlur(blur)))
    return img


def icon(size):
    im = Image.open(ICON).convert("RGBA").resize((size, size), Image.LANCZOS)
    if ICON_RADIUS:
        mask = Image.new("L", (size, size), 0)
        ImageDraw.Draw(mask).rounded_rectangle(
            (0, 0, size - 1, size - 1), int(size * ICON_RADIUS), fill=255
        )
        alpha = Image.composite(im.getchannel("A"), mask, mask)
        im.putalpha(alpha)
    return im


def phone(img, name, cx, top, width):
    """Pastes a raw screen in a rounded frame centred on cx, running off the bottom."""
    screen = Image.open(RAW / f"{name}.png").convert("RGB")
    sh = round(screen.height * width / screen.width)
    screen = screen.resize((width, sh), Image.LANCZOS)
    bezel = max(6, width // 40)
    radius = width // 9
    x0 = cx - width // 2 - bezel
    frame = (x0, top, x0 + width + 2 * bezel, top + sh + 2 * bezel)
    shadow = Image.new("L", img.size, 0)
    ImageDraw.Draw(shadow).rounded_rectangle(
        (frame[0], frame[1] + width // 20, frame[2], frame[3]), radius + bezel, fill=200
    )
    img.paste((0, 0, 0), (0, 0), shadow.filter(ImageFilter.GaussianBlur(width // 10)))
    draw = ImageDraw.Draw(img)
    draw.rounded_rectangle(frame, radius + bezel, fill=BEZEL, outline=EDGE, width=2)
    mask = Image.new("L", screen.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, width - 1, sh - 1), radius, fill=255)
    img.paste(screen, (x0 + bezel, top + bezel), mask)


def showcase():
    w, h = 1920, 1080
    img = canvas(w, h, [((260, 420, 1660, 1500), 150, 220), ((-300, -400, 700, 300), 60, 200)])
    draw = ImageDraw.Draw(img)
    # Header, centred: icon and name on one line, tagline under it.
    head, sub = font(TITLE_FONT, 84), font(BODY_FONT, 36)
    size, gap = 96, 28
    name_w = draw.textlength(NAME, font=head)
    x = round((w - size - gap - name_w) / 2)
    img.paste(icon(size), (x, 86), icon(size))
    draw.text((x + size + gap, 86 + size / 2), NAME, font=head, fill=INK, anchor="lm")
    draw.text((w / 2, 236), TAGLINE, font=sub, fill=MUTED, anchor="mm")
    # Three phones: the side ones lower and smaller, all inside the middle 4:3.
    centre, left, right = SCREENS
    phone(img, left, 520, 410, 350)
    phone(img, right, 1400, 410, 350)
    phone(img, centre, 960, 330, 420)
    img.save(SHOWCASE_OUT, optimize=True)
    return SHOWCASE_OUT


def feature():
    w, h = 1024, 500
    img = canvas(w, h, [((520, 60, 1260, 760), 150, 140), ((-260, -300, 360, 220), 50, 120)])
    draw = ImageDraw.Draw(img)
    img.paste(icon(76), (72, 112), icon(76))
    size = 68  # shrink long names so they stay clear of the phones
    while draw.textlength(NAME, font=font(TITLE_FONT, size)) > 430:
        size -= 2
    head, sub = font(TITLE_FONT, size), font(BODY_FONT, 27)
    draw.text((68, 268), NAME, font=head, fill=INK, anchor="ls")
    y = 290
    for line in FEATURE_TAGLINE.split("\n"):
        draw.text((72, y), line, font=sub, fill=MUTED)
        y += 38
    front, back = SCREENS[:2]
    phone(img, back, 880, 96, 210)
    phone(img, front, 700, 50, 240)
    img.save(FEATURE_OUT, optimize=True)
    shutil.copy(FEATURE_OUT, FASTLANE / "featureGraphic.png")
    return FEATURE_OUT


if __name__ == "__main__":
    for out in (feature(), showcase()):
        print(out.relative_to(ROOT))
