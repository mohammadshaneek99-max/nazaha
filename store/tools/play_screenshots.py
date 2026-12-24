#!/usr/bin/env python3
"""
Turns the store screenshots rendered by app/test/store_screens_test.dart into Google Play phone screenshots.
Play refuses an image whose long side is more than twice its short side, so each 1320 x 2868 render is
scaled to the height of a 1080 x 1920 canvas and the sides are filled with the render's own background.
Usage:
  git fetch origin screenshots && git archive origin/screenshots store | tar -x -C /tmp/nazaha-shots
  python3 store/tools/play_screenshots.py /tmp/nazaha-shots/store
Writes store/assets/play/<ar|en>/phone/<name>.png (24-bit, no alpha).
"""
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "store", "assets", "play")
SOURCE_SIZE = "1320x2868"
WIDTH, HEIGHT = 1080, 1920
EDGE_TOLERANCE = 6


def uniform_edges(image):
    """True when the left and right columns are one flat colour, so widening the canvas leaves no seam."""
    background = image.getpixel((0, 0))
    columns = (0, image.width - 1)
    return all(
        max(abs(a - b) for a, b in zip(image.getpixel((x, y)), background)) <= EDGE_TOLERANCE
        for x in columns for y in range(0, image.height, 8)
    )


def convert(source, target):
    with Image.open(source) as opened:
        image = opened.convert("RGB")
    if not uniform_edges(image):
        raise SystemExit(f"{source}: the side edges are not a flat background")
    width = round(image.width * HEIGHT / image.height)
    canvas = Image.new("RGB", (WIDTH, HEIGHT), image.getpixel((0, 0)))
    canvas.paste(image.resize((width, HEIGHT), Image.LANCZOS), ((WIDTH - width) // 2, 0))
    canvas.save(target)


def main(store):
    count = 0
    for locale in sorted(os.listdir(store)):
        folder = os.path.join(store, locale, SOURCE_SIZE)
        if not os.path.isdir(folder):
            continue
        out = os.path.join(OUT, locale, "phone")
        os.makedirs(out, exist_ok=True)
        for name in sorted(os.listdir(folder)):
            if name.endswith(".png"):
                convert(os.path.join(folder, name), os.path.join(out, name))
                count += 1
    if count == 0:
        raise SystemExit(f"no {SOURCE_SIZE} screenshots under {store}")
    print(f"{count} screenshots, {WIDTH} x {HEIGHT}, in {os.path.relpath(OUT, ROOT)}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    main(sys.argv[1])
