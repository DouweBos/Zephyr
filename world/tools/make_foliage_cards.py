#!/usr/bin/env python3
"""Composes leaf-spray card textures for Zephyr World's trees from Poly Haven's photographed single leaves.

Leaves are cut from island_tree_02's leaf atlas by their alpha, then laid along drawn twigs, alternating sides, each
turned, scaled and shaded a little differently. Writes colour (RGBA, alpha = coverage) and a tangent-space normal map
with each leaf's normals turned with it, into world/assets/generated/foliage. Needs Pillow and numpy.

    python3 -I world/tools/make_foliage_cards.py
"""
import math
import pathlib
import random

import numpy as np
from PIL import Image, ImageDraw

WORLD = pathlib.Path(__file__).resolve().parent.parent
SRC = WORLD / "assets/polyhaven/textures/island_tree_02"
OUT = WORLD / "assets/generated/foliage"
SIZE = 1024


def load_leaves():
    """Each leaf in the atlas as (rgba, normal) crops, pointing up (stem at the bottom)."""
    diff = Image.open(SRC / "island_tree_02_leaves_diff_2k.jpg").convert("RGB")
    alpha = Image.open(SRC / "island_tree_02_leaves_alpha_2k.jpg").convert("L")
    normal = Image.open(SRC / "island_tree_02_leaves_nor_gl_2k.jpg").convert("RGB")
    mask = alpha.point(lambda a: 255 if a > 100 else 0)
    small = mask.resize((256, 256), Image.NEAREST)
    labels = small.copy()
    boxes = []
    label = 1
    px = labels.load()
    for y in range(256):
        for x in range(256):
            if px[x, y] == 255:
                ImageDraw.floodfill(labels, (x, y), label)
                arr = np.asarray(labels)
                ys, xs = np.nonzero(arr == label)
                if len(xs) > 120:
                    s = 2048 / 256
                    boxes.append((int(xs.min() * s) - 4, int(ys.min() * s) - 4, int((xs.max() + 1) * s) + 4,
                                  int((ys.max() + 1) * s) + 4))
                label += 1
                if label == 255:
                    break
    leaves = []
    for box in boxes:
        rgba = diff.crop(box).convert("RGBA")
        rgba.putalpha(alpha.crop(box))
        leaves.append((rgba, normal.crop(box)))
    return leaves


def turn_normal(normal_img, angle):
    """Rotates a tangent-space normal map's image and its vectors by `angle` degrees (counter-clockwise)."""
    n = np.asarray(normal_img, dtype=np.float32) / 127.5 - 1.0
    a = math.radians(angle)
    # Image y runs down but the map's green points up, so a counter-clockwise turn on screen turns (x, y) the same way.
    x = n[..., 0] * math.cos(a) - n[..., 1] * math.sin(a)
    y = n[..., 0] * math.sin(a) + n[..., 1] * math.cos(a)
    out = np.dstack([x, y, n[..., 2]])
    img = Image.fromarray(((out + 1.0) * 127.5).clip(0, 255).astype(np.uint8), "RGB")
    return img.rotate(angle, Image.BICUBIC, expand=True, fillcolor=(128, 128, 255))


def spray(leaves, seed, count, leaf_px, spread):
    rng = random.Random(seed)
    colour = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    normal = Image.new("RGB", (SIZE, SIZE), (128, 128, 255))
    draw = ImageDraw.Draw(colour)
    # A main twig up the card, with side twigs; leaves hang off both.
    twigs = []
    base, tip = (SIZE * 0.5, SIZE * 0.98), (SIZE * (0.5 + rng.uniform(-0.08, 0.08)), SIZE * 0.08)
    twigs.append((base, tip, 9))
    for k in range(5):
        t = 0.25 + 0.14 * k
        start = (base[0] + (tip[0] - base[0]) * t, base[1] + (tip[1] - base[1]) * t)
        side = -1 if k % 2 else 1
        length = SIZE * rng.uniform(0.22, 0.34) * (1.1 - t * 0.5)
        ang = math.radians(90 + side * rng.uniform(35, 60))
        end = (start[0] + math.cos(ang) * length * spread, start[1] - math.sin(ang) * length)
        twigs.append((start, end, 5))
    for a, b, w in twigs:
        draw.line([a, b], fill=(88, 70, 48, 255), width=w)
    placed = 0
    while placed < count:
        a, b, _ = twigs[rng.randrange(len(twigs))]
        t = rng.uniform(0.15, 1.0)
        at = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
        along = math.degrees(math.atan2(-(b[1] - a[1]), b[0] - a[0]))
        side = rng.choice([-1, 1])
        angle = along - 90 + side * rng.uniform(25, 70)  # degrees off "up" for the leaf sprite
        rgba, nmap = leaves[rng.randrange(len(leaves))]
        scale = leaf_px * rng.uniform(0.75, 1.15) / max(rgba.size)
        size = (max(4, int(rgba.width * scale)), max(4, int(rgba.height * scale)))
        leaf = rgba.resize(size, Image.LANCZOS)
        shade = rng.uniform(0.78, 1.12)
        warm = rng.uniform(-0.05, 0.05)
        arr = np.asarray(leaf, dtype=np.float32)
        arr[..., 0] *= shade * (1 + warm)
        arr[..., 1] *= shade
        arr[..., 2] *= shade * (1 - warm)
        leaf = Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA").rotate(angle, Image.BICUBIC, expand=True)
        lnorm = turn_normal(nmap.resize(size, Image.LANCZOS), angle)
        # Stem end at the twig: the sprite's bottom centre, turned with it.
        r = math.radians(angle)
        stem = (size[1] / 2) * 0.95
        cx = at[0] - math.sin(r) * stem * -1 - leaf.width / 2
        cy = at[1] - math.cos(r) * stem - leaf.height / 2
        pos = (int(cx), int(cy))
        colour.alpha_composite(leaf, pos)
        normal.paste(lnorm, pos, leaf.getchannel("A"))
        placed += 1
    return colour, normal


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    leaves = load_leaves()
    print(f"{len(leaves)} leaves")
    # Two sprays side by side in one atlas; tree cards pick a half by their uv.
    variants = [(11, 46, 250, 1.25), (23, 36, 270, 1.0)]
    colour_atlas = Image.new("RGBA", (SIZE * 2, SIZE), (0, 0, 0, 0))
    normal_atlas = Image.new("RGB", (SIZE * 2, SIZE), (128, 128, 255))
    for k, (seed, count, leaf_px, spread) in enumerate(variants):
        colour, normal = spray(leaves, seed, count, leaf_px, spread)
        colour_atlas.paste(colour, (k * SIZE, 0))
        normal_atlas.paste(normal, (k * SIZE, 0))
    colour_atlas.save(OUT / "broadleaf_color.png")
    normal_atlas.save(OUT / "broadleaf_normal.png")


if __name__ == "__main__":
    main()
