# Lettering for kits and bikes: invented brand names set in Barlow Condensed (SIL OFL, fetched to .cache/fonts),
# one word per row of a mask texture, all at one size and centred, so shaders print them from an 8:1 box.
#
#   python3 -I tools/make_prints.py
import os

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
FONTS = os.path.join(HERE, "..", ".cache", "fonts")
OUT = os.path.join(HERE, "..", "assets", "generated", "prints", "words.png")
ROW = 256
# Row order is the shaders' contract (the ride engine's dressing.wgsl).
WORDS = [("ZEPHYR", "ExtraBold"), ("ZEPHYR CARBON 50", "ExtraBold"), ("ZEPHYR RACE 28", "SemiBoldItalic"),
         ("POLDERWIND", "ExtraBold"), ("KLIMMER", "ExtraBold"), ("NOORDKAAP", "ExtraBold"), ("DIJKZICHT", "ExtraBold"),
         ("ZEPHYR", "SemiBoldItalic")]


def main():
    width = ROW * 8
    sheet = Image.new("L", (width, ROW * len(WORDS)), 0)
    draw = ImageDraw.Draw(sheet)
    for row, (word, style) in enumerate(WORDS):
        font = ImageFont.truetype(os.path.join(FONTS, "BarlowCondensed-%s.ttf" % style), 220)
        box = draw.textbbox((0, 0), word, font=font)
        w, h = box[2] - box[0], box[3] - box[1]
        scale = min(1.0, (width - 40) / w)
        if scale < 1.0:
            font = ImageFont.truetype(os.path.join(FONTS, "BarlowCondensed-%s.ttf" % style), int(220 * scale))
            box = draw.textbbox((0, 0), word, font=font)
            w, h = box[2] - box[0], box[3] - box[1]
        draw.text(((width - w) / 2 - box[0], row * ROW + (ROW - h) / 2 - box[1]), word, fill=255, font=font)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    sheet.save(OUT)
    print("WROTE", OUT)


main()
