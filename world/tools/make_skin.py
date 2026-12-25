# The rider's skin from MakeHuman's CC0 young male skin: its colour map, and a fine normal map of pores and creases
# from the colour's high frequencies. Reads world/.cache/mh (the system assets pack, see make_rider.py).
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
MH = os.path.join(HERE, "..", ".cache", "mh")
OUT = os.path.join(HERE, "..", "assets", "generated", "rider")


def main():
    os.makedirs(OUT, exist_ok=True)
    skin = Image.open(os.path.join(MH, "skins/young_caucasian_male/young_lightskinned_male_diffuse.png")).convert("RGB")
    skin.save(os.path.join(OUT, "skin_color.jpg"), quality=92)
    lum = skin.convert("L")
    high = np.asarray(lum, np.float32) - np.asarray(lum.filter(ImageFilter.GaussianBlur(6)), np.float32)
    dy, dx = np.gradient(high / 255.0)
    strength = 6.0
    n = np.dstack([-dx * strength, dy * strength, np.ones_like(dx)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8)).save(os.path.join(OUT, "skin_normal.png"))
    brows = Image.open(os.path.join(MH, "eyebrows/eyebrow001/eyebrow001.png")).convert("RGBA")
    brows.save(os.path.join(OUT, "brows.png"))
    print("WROTE", OUT)


if __name__ == "__main__":
    sys.exit(main())
