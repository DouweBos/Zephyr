# The riders' skins from MakeHuman's CC0 skins: each one's colour map, a fine normal map of pores and creases from the
# colour's high frequencies, and its mean colour (skins.json), so Zephyr World can tint it to the app's skin tones.
# Reads world/.cache/mh, the MakeHuman system assets pack (see make_rider.py).
import json
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
MH = os.path.join(HERE, "..", ".cache", "mh")
OUT = os.path.join(HERE, "..", "assets", "generated", "rider")
SKINS = {
    "young_caucasian_male": ("young_lightskinned_male_diffuse.png", False),
    "young_asian_male": ("young_lightskinned_male_diffuse3.png", False),
    "middleage_african_male": ("middleage_darkskinned_male_diffuse.png", False),
    "young_caucasian_female": ("young_lightskinned_female_diffuse.png", True),
    "young_african_female": ("young_darkskinned_female_diffuse.png", True),
}


def main():
    os.makedirs(OUT, exist_ok=True)
    index = {}
    for name, (file, female) in SKINS.items():
        skin = Image.open(os.path.join(MH, "skins", name, file)).convert("RGB")
        skin.save(os.path.join(OUT, "skin_%s.jpg" % name), quality=92)
        lum = skin.convert("L")
        high = np.asarray(lum, np.float32) - np.asarray(lum.filter(ImageFilter.GaussianBlur(6)), np.float32)
        dy, dx = np.gradient(high / 255.0)
        n = np.dstack([-dx * 6.0, dy * 6.0, np.ones_like(dx)])
        n /= np.linalg.norm(n, axis=2, keepdims=True)
        Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8)).save(
            os.path.join(OUT, "skin_%s_normal.jpg" % name), quality=90)
        # The torso and legs, clear of the background, stand for the whole.
        mean = np.asarray(skin, np.float32)[300:1500, 300:1100].reshape(-1, 3).mean(0) / 255
        index[name] = {"female": female, "mean": [round(float(c), 4) for c in mean]}
    with open(os.path.join(OUT, "skins.json"), "w") as f:
        json.dump(index, f, indent=1)
    Image.open(os.path.join(MH, "eyebrows/eyebrow001/eyebrow001.png")).convert("RGBA").save(os.path.join(OUT, "brows.png"))
    print("WROTE", OUT)


if __name__ == "__main__":
    sys.exit(main())
