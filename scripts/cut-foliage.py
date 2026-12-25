#!/usr/bin/env python3
"""Cuts Zephyr Ride's grass clumps and leaves out of Poly Haven's photographed plant atlases (CC0).

The atlases sit on black, so alpha comes from brightness. Output is grey (the shaders tint it with the island's
palette) with alpha, into app/Zephyr/Zephyr/Ride/World/Textures. Needs Pillow and numpy.

    python3 scripts/cut-foliage.py
"""
import io
import pathlib
import urllib.request

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = pathlib.Path(__file__).resolve().parent.parent / "app/Zephyr/Zephyr/Ride/World/Textures"
BASE = "https://dl.polyhaven.org/file/ph-assets/Models/jpg/2k"
GRASS = f"{BASE}/grass_medium_01/grass_medium_01_diff_2k.jpg"
LEAVES = f"{BASE}/tree_small_02/tree_small_02_leaves_diff_2k.jpg"

# Single leaves in the leaf atlas (2048 px), each a box around one blade, clear of its neighbours.
LEAF_BOXES = [(1160, 590, 1400, 760), (1160, 880, 1404, 1040), (1180, 1090, 1400, 1220), (510, 850, 820, 1020)]
# Pre-rendered clumps in the grass atlas, as (left, top, right, bottom) in its 2048 px, above the padding smear.
CLUMPS = [(410, 1534, 1000, 1798), (500, 1824, 1010, 2018), (1180, 1774, 1600, 2024)]


def fetch(url):
    with urllib.request.urlopen(url) as response:
        return Image.open(io.BytesIO(response.read())).convert("RGB")


def grey_alpha(image, floor=0.035, ramp=0.05, white=0.92):
    rgb = np.asarray(image, dtype=np.float32) / 255
    lum = rgb @ np.array([0.3, 0.59, 0.11], dtype=np.float32)
    alpha = np.clip((lum - floor) / ramp, 0, 1)
    grey = np.clip(lum / max(np.percentile(lum[alpha > 0.5], 92), 1e-3) * white, 0, 1)
    return Image.fromarray((np.dstack([grey, grey, grey, alpha]) * 255).astype(np.uint8), "RGBA")


def single_leaf(atlas, box):
    """The blob at the box's centre: eroding first drops the thin padding smears and stems touching it."""
    crop = atlas.crop(box)
    cut = grey_alpha(crop, floor=0.04, ramp=0.06, white=0.9)
    solid = cut.getchannel("A").point(lambda a: 255 if a > 128 else 0)
    core = solid.filter(ImageFilter.MinFilter(17))
    ImageDraw.floodfill(core, (core.width // 2, core.height // 2), 128)
    blob = np.asarray(core.point(lambda a: 255 if a == 128 else 0).filter(ImageFilter.MaxFilter(17)), dtype=np.float32)
    alpha = np.minimum(np.asarray(cut.getchannel("A"), dtype=np.float32), blob)
    rgba = np.asarray(cut).copy()
    rgba[..., 3] = alpha.astype(np.uint8)
    # Lay the blade along x by its principal axis, then keep the ellipse around it, which drops the smears beside it.
    ys, xs = np.nonzero(alpha > 128)
    angle = np.degrees(0.5 * np.arctan2(2 * np.cov(xs, ys)[0, 1], np.var(xs) - np.var(ys)))
    leaf = Image.fromarray(rgba, "RGBA").rotate(angle, Image.BICUBIC, expand=True)
    box = Image.fromarray(np.uint8(blob), "L").rotate(angle, Image.BICUBIC, expand=True).point(lambda a: 255 if a > 128 else 0).getbbox()
    leaf = leaf.crop(box)
    ellipse = Image.new("L", leaf.size)
    ImageDraw.Draw(ellipse).ellipse((0.01 * leaf.width, 0.03 * leaf.height, 0.99 * leaf.width, 0.97 * leaf.height), fill=255)
    rgba = np.asarray(leaf).copy()
    rgba[..., 3] = np.minimum(rgba[..., 3], np.asarray(ellipse.filter(ImageFilter.GaussianBlur(1.5))))
    leaf = Image.fromarray(rgba, "RGBA")
    return leaf


def main():
    grass = fetch(GRASS)
    sheet = Image.new("RGBA", (1536, 512))
    for k, box in enumerate(CLUMPS):
        # Each clump fills a square column; the card's 2.3:1 shape stretches it back to its own proportions.
        sheet.paste(grey_alpha(grass.crop(box)).resize((512, 500), Image.LANCZOS), (k * 512, 12))
    sheet.save(OUT / "grass_clumps.png")

    # Leaves in 256 x 128 cells, pointing along x; LeafTexture scatters them into clusters.
    atlas = fetch(LEAVES)
    sprites = Image.new("RGBA", (256 * len(LEAF_BOXES), 128))
    for k, box in enumerate(LEAF_BOXES):
        leaf = single_leaf(atlas, box)
        leaf.thumbnail((248, 120), Image.LANCZOS)
        sprites.paste(leaf, (k * 256 + (256 - leaf.width) // 2, (128 - leaf.height) // 2))
    sprites.save(OUT / "leaf_sprites.png")


if __name__ == "__main__":
    main()
