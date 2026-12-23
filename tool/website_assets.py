#!/usr/bin/env python3
"""Rebuilds the website's logo, icons and screenshots from the app.

1. cd apps/flutter && SHOTS_DIR=/tmp/shots flutter test test/store_shots_test.dart
2. python3 tool/website_assets.py /tmp/shots

Needs Pillow.
"""
import sys

from PIL import Image, ImageDraw, ImageFont

from app_icons import APP, LAYERS, rounded, square

ROOT = APP.parent.parent
SITE = ROOT / "website"
FONT = APP / "assets/fonts/SchibstedGrotesk.ttf"


def svg():
    paths = "".join(f'<path fill="{c}" d="{d}"/>' for c, d in LAYERS)
    text = (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
        '<defs><linearGradient id="t" x1="0" y1="0" x2="0" y2="1">'
        '<stop offset="0" stop-color="#1C2236"/><stop offset="1" stop-color="#0B0D12"/>'
        "</linearGradient></defs>"
        '<rect width="100" height="100" rx="22" fill="url(#t)"/>'
        f'<g transform="translate(12 14) scale(0.72)">{paths}</g></svg>\n'
    )
    for path in (SITE / "favicon.svg", SITE / "assets/logo.svg"):
        path.write_text(text)


def font(size, weight):
    f = ImageFont.truetype(str(FONT), size)
    f.set_variation_by_name(weight)
    return f


def social_card(shots):
    img = Image.new("RGB", (1200, 630), (16, 17, 20))
    phone = Image.open(shots / "web-phone-overview.png").convert("RGB")
    phone = phone.resize((320, round(phone.height * 320 / phone.width)), Image.LANCZOS)
    mask = Image.new("L", phone.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, phone.width - 1, phone.height - 1), 36, fill=255)
    img.paste(phone, (800, 56), mask)
    icon = rounded(112)
    img.paste(icon, (80, 150), icon)
    draw = ImageDraw.Draw(img)
    draw.text((76, 296), "ArrDeck", font=font(92, b"Bold"), fill=(244, 244, 246))
    for i, line in enumerate(["Your media servers,", "in one remote."]):
        draw.text((80, 420 + i * 48), line, font=font(38, b"Regular"), fill=(169, 171, 179))
    img.save(SITE / "assets/og-image.png", optimize=True)


def main():
    shots = __import__("pathlib").Path(sys.argv[1])
    svg()
    square(180).save(SITE / "assets/apple-touch-icon.png")
    rounded(512).save(SITE / "assets/icon-512.png")
    for name, source in [("desktop-overview", "web-desktop-overview")] + [
        (f"phone-{n}", f"web-phone-{n}") for n in ("overview", "queue", "library", "calendar")
    ]:
        Image.open(shots / f"{source}.png").convert("RGB").save(
            SITE / f"assets/{name}.webp", quality=90, method=6
        )
    social_card(shots)


if __name__ == "__main__":
    main()
