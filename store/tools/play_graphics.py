#!/usr/bin/env python3
"""
Draws the Google Play listing graphics from the brand icon and the app's own font:
  store/assets/play/icon-512.png                   512 x 512, the launcher icon
  store/assets/play/feature-<ar|en>-1024x500.png   feature graphic, 24-bit, no alpha
Usage:  python3 store/tools/play_graphics.py      (needs Pillow built with libraqm for Arabic shaping)
"""
import os

from PIL import Image, ImageDraw, ImageFont, features

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ICON = os.path.join(ROOT, "app", "assets", "brand", "icon.png")
FONTS = os.path.join(ROOT, "app", "assets", "fonts")
OUT = os.path.join(ROOT, "store", "assets", "play")

WIDTH, HEIGHT = 1024, 500
MARGIN = 72
TEXT, TEXT_2 = (238, 243, 255), (180, 194, 230)

FEATURES = {
    "ar": dict(name="نزاهة", line="مراقبة الهاتف وقت الامتحان", direction="rtl", language="ar"),
    "en": dict(name="Nazaha", line="Phone monitoring in exam halls", direction="ltr", language="en"),
}


def font(weight, size):
    return ImageFont.truetype(os.path.join(FONTS, f"IBMPlexSansArabic-{weight}.ttf"), size)


def feature(icon, name, line, direction, language):
    """The icon sits at the reading-start edge; its outer column is stretched to fill the rest, so no seam shows."""
    rtl = direction == "rtl"
    mark = icon.resize((HEIGHT, HEIGHT), Image.LANCZOS)
    edge = mark.crop((0, 0, 1, HEIGHT) if rtl else (HEIGHT - 1, 0, HEIGHT, HEIGHT))
    image = edge.resize((WIDTH, HEIGHT), Image.NEAREST)
    image.paste(mark, (WIDTH - HEIGHT, 0) if rtl else (0, 0))

    draw = ImageDraw.Draw(image)
    # The icon's outer tenth is empty background, so the text may start inside it.
    x = WIDTH - HEIGHT + 44 if rtl else HEIGHT - 44
    anchor = "rs" if rtl else "ls"
    shaping = dict(direction=direction, language=language)
    draw.text((x, 262), name, font=font("Bold", 112), fill=TEXT, anchor=anchor, **shaping)
    draw.text((x, 330), line, font=font("Medium", 32), fill=TEXT_2, anchor=anchor, **shaping)
    box = draw.textbbox((x, 330), line, font=font("Medium", 32), anchor=anchor, **shaping)
    if box[0] < MARGIN or box[2] > WIDTH - MARGIN:
        raise SystemExit(f"feature graphic ({language}): the line does not fit")
    return image


def main():
    if not features.check("raqm"):
        raise SystemExit("Pillow has no libraqm: Arabic would be drawn unshaped")
    os.makedirs(OUT, exist_ok=True)
    icon = Image.open(ICON).convert("RGB")
    icon.resize((512, 512), Image.LANCZOS).save(os.path.join(OUT, "icon-512.png"))
    for code, text in FEATURES.items():
        feature(icon, **text).save(os.path.join(OUT, f"feature-{code}-{WIDTH}x{HEIGHT}.png"))
    for name in sorted(os.listdir(OUT)):
        if name.endswith(".png"):
            with Image.open(os.path.join(OUT, name)) as image:
                print(name, image.size, image.mode)


if __name__ == "__main__":
    main()
