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
# make_rider.py's HAIR_STYLES and rider_face.py's BROWS.
HAIR = ["short01", "short02", "short04", "ponytail01", "bob01"]
BROWS = ["eyebrow001", "eyebrow009", "eyebrow006", "eyebrow003"]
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
    for style in HAIR:
        hair(style)
    for style in BROWS:
        Image.open(os.path.join(MH, "eyebrows", style, style + ".png")).convert("RGBA").save(os.path.join(OUT, "brows_%s.png" % style))
    pores()
    print("WROTE", OUT)


def hair(style):
    """A hair style's cards in grey, their mean brought to half so Zephyr World tints them to any colour."""
    image = Image.open(os.path.join(MH, "hair", style, style + "_diffuse.png")).convert("RGBA").resize((1024, 1024), Image.LANCZOS)
    px = np.asarray(image, np.float32) / 255
    lum = px[..., :3] @ np.array([0.3, 0.59, 0.11], np.float32)
    lum *= 0.5 / max(float(lum[px[..., 3] > 0.5].mean()), 1e-3)
    grey = np.clip(lum, 0, 1)[..., None].repeat(3, 2)
    out = np.dstack([grey, px[..., 3:]])
    Image.fromarray((out * 255).astype(np.uint8)).save(os.path.join(OUT, "hair_%s.png" % style))


def pores(size=512, seed=7):
    """A tiling normal map of skin's pores and fine creases, for the skin shader to lay over the photographed skin
    close up: band-passed noise (pores some 1/60 of a tile apart, creases longer) as height."""
    rng = np.random.default_rng(seed)
    f = np.fft.fftfreq(size)[:, None] ** 2 + np.fft.fftfreq(size)[None, :] ** 2
    f = np.sqrt(f)
    pits = np.exp(-((f - 1 / 9) / 0.03) ** 2)
    creases = np.exp(-((f - 1 / 40) / 0.012) ** 2) * 0.5
    height = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((size, size))) * (pits + creases)))
    height = (height - height.mean()) / height.std()
    # Pores are pits: the deep tail sharpened, the rest left soft.
    height = np.where(height < -1.2, height * 1.8, height * 0.6)
    dy, dx = np.gradient(height)
    n = np.dstack([-dx * 0.35, dy * 0.35, np.ones_like(dx)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8)).save(os.path.join(OUT, "pores.png"))


if __name__ == "__main__":
    sys.exit(main())
