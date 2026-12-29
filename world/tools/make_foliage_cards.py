#!/usr/bin/env python3
"""Composes leaf-spray card textures for Zephyr World's trees from Poly Haven's photographed single leaves, and the
grass tufts its clumps are made of.

Leaves are cut from tree_small_02's 4k leaf atlas (a temperate, beech-like leaf) by their alpha, then laid along drawn twigs, alternating sides, each
turned, scaled and shaded a little differently, casting a soft shadow on the leaves under it and darker toward the twig,
then closes the sprays into soft, lobed masses with only a hint of each leaf, so crowns read as colour masses with clean
silhouettes rather than leaf noise. Writes colour (RGBA, alpha = coverage) and
a tangent-space normal map with each leaf's normals turned with it, into world/assets/generated/foliage. Needs Pillow
and numpy.

    python3 -I world/tools/fetch_assets.py --tools && python3 -I world/tools/make_foliage_cards.py
"""
import math
import pathlib
import random

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

WORLD = pathlib.Path(__file__).resolve().parent.parent
SRC = WORLD / "assets/polyhaven/textures/tree_small_02"
OUT = WORLD / "assets/generated/foliage"
SIZE = 2048


def load_leaves():
    """Each leaf blade in the atlas as (rgba, normal) crops, pointing up. The atlas lays its leaves sideways, and its
    alpha keeps the padding the model's UVs hid: opening the mask wider than those stubs, narrower than a blade, leaves
    just the blades."""
    diff = Image.open(SRC / "tree_small_02_leaves_diff_4k.jpg").convert("RGB")
    alpha = Image.open(SRC / "tree_small_02_leaves_alpha_4k.jpg").convert("L")
    normal = Image.open(SRC / "tree_small_02_leaves_nor_gl_4k.jpg").convert("RGB")
    small = alpha.resize((1024, 1024), Image.BILINEAR).point(lambda a: 255 if a > 128 else 0)
    # A round opening (blurred and thresholded), as a square one cuts the blades' tips off flat.
    eroded = small.filter(ImageFilter.GaussianBlur(12)).point(lambda a: 255 if a > 240 else 0)
    blades = eroded.filter(ImageFilter.GaussianBlur(12)).point(lambda a: 255 if a > 50 else 0)
    # A little wider again so the tips come back, but never the stubs.
    near = blades.filter(ImageFilter.GaussianBlur(3)).point(lambda a: 255 if a > 128 else 0).resize(alpha.size, Image.BILINEAR)
    mask = ImageChops.multiply(alpha, near.point(lambda a: 255 if a > 128 else 0))
    labels = blades.resize((256, 256), Image.NEAREST)
    px = labels.load()
    leaves, label = [], 1
    for y in range(256):
        for x in range(256):
            if px[x, y] != 255:
                continue
            ImageDraw.floodfill(labels, (x, y), label)
            ys, xs = np.nonzero(np.asarray(labels) == label)
            label += 1
            w, h = xs.max() - xs.min() + 1, ys.max() - ys.min() + 1
            # Single blades only: not the bark strip, not a fragment.
            if not (20 <= w <= 70 and 10 <= h <= 45 and len(xs) < 2000):
                continue
            box = (int(xs.min() * 16) - 200, int(ys.min() * 16) - 200, int((xs.max() + 1) * 16) + 200, int((ys.max() + 1) * 16) + 200)
            own = labels.resize(alpha.size, Image.NEAREST).crop(box).point(lambda v, l=label - 1: 255 if v == l else 0)
            own = own.filter(ImageFilter.MaxFilter(129))
            rgba = diff.crop(box).convert("RGBA")
            rgba.putalpha(ImageChops.multiply(mask.crop(box), own))
            rgba = rgba.crop(rgba.getchannel("A").getbbox())
            # Leave out the rust-spotted ones.
            arr = np.asarray(rgba, dtype=np.float32)
            rust = (arr[..., 0] > arr[..., 1] * 1.15) & (arr[..., 3] > 128)
            if rust.sum() > 0.01 * (arr[..., 3] > 128).sum():
                continue
            nmap = normal.crop(box).crop(ImageChops.multiply(mask.crop(box), own).getbbox())
            leaves.append((rgba.rotate(-90, expand=True), turn_normal(nmap, -90)))
            if label == 255:
                return leaves
    return leaves


def load_sprigs():
    """The fir sprigs from fir_sapling_medium's twig atlas, leaving out its bark strip, loose needles and bare twig."""
    src = WORLD / "assets/polyhaven/textures/fir_sapling_medium"
    return cut(src / "fir_sapling_medium_twigs_diff_4k.jpg", src / "fir_sapling_medium_twigs_alpha_4k.jpg",
               src / "fir_sapling_medium_twigs_nor_gl_4k.jpg",
               keep=lambda b: b[0] > 4096 * 0.17 and b[3] < 4096 * 0.84 and b[3] - b[1] > 440)


def cut(diff_path, alpha_path, normal_path, keep=lambda box: True):
    """The separate pieces of an atlas, found by their alpha, as (rgba, normal) crops."""
    diff = Image.open(diff_path).convert("RGB")
    alpha = Image.open(alpha_path).convert("L")
    normal = Image.open(normal_path).convert("RGB")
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
                    s = alpha.width / 256
                    boxes.append(((int(xs.min() * s) - 4, int(ys.min() * s) - 4, int((xs.max() + 1) * s) + 4,
                                   int((ys.max() + 1) * s) + 4), label))
                label += 1
                if label == 255:
                    break
    leaves = []
    # Each piece keeps only its own region (grown a little), not neighbours that reach into its box.
    regions = labels.resize(alpha.size, Image.NEAREST)
    for box, label in boxes:
        if not keep(box):
            continue
        own = regions.crop(box).point(lambda v, label=label: 255 if v == label else 0).filter(ImageFilter.MaxFilter(33))
        rgba = diff.crop(box).convert("RGBA")
        rgba.putalpha(ImageChops.multiply(alpha.crop(box), own))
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


def place(colour, normal, sprite, sprite_normal, pos):
    """Lays a leaf or sprig on the card: first its soft shadow on what's already there (light from the top left), then
    the sprite and its normals."""
    alpha = Image.new("L", colour.size, 0)
    alpha.paste(sprite.getchannel("A"), (pos[0] + SIZE // 120, pos[1] + SIZE // 80))
    shadow = np.asarray(alpha.filter(ImageFilter.GaussianBlur(SIZE / 220)), dtype=np.float32) / 255.0
    arr = np.asarray(colour, dtype=np.float32)
    arr[..., :3] *= (1.0 - 0.5 * shadow)[..., None]
    colour.paste(Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA"))
    colour.alpha_composite(sprite, pos)
    normal.paste(sprite_normal, pos, sprite.getchannel("A"))


def spray(leaves, seed, count, leaf_px, spread):
    rng = random.Random(seed)
    colour = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    normal = Image.new("RGB", (SIZE, SIZE), (128, 128, 255))
    draw = ImageDraw.Draw(colour)
    # A main twig up the card, with side twigs; leaves hang off both.
    twigs = []
    base, tip = (SIZE * 0.5, SIZE * 0.98), (SIZE * (0.5 + rng.uniform(-0.08, 0.08)), SIZE * 0.08)
    twigs.append((base, tip, 18))
    for k in range(5):
        t = 0.25 + 0.14 * k
        start = (base[0] + (tip[0] - base[0]) * t, base[1] + (tip[1] - base[1]) * t)
        side = -1 if k % 2 else 1
        length = SIZE * rng.uniform(0.22, 0.34) * (1.1 - t * 0.5)
        ang = math.radians(90 + side * rng.uniform(35, 60))
        end = (start[0] + math.cos(ang) * length * spread, start[1] - math.sin(ang) * length)
        twigs.append((start, end, 10))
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
        # Darker in toward the twig, where the spray shades itself.
        shade = rng.uniform(0.74, 1.12) * (0.7 + 0.3 * (1.0 - at[1] / SIZE))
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
        place(colour, normal, leaf, lnorm, (int(cx), int(cy)))
        placed += 1
    return colour, normal


def conifer_spray(sprigs, seed, count, sprig_px):
    """A fir branch end: a stem up the card with sprigs off both sides, angled forward, and one at the tip."""
    rng = random.Random(seed)
    colour = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    normal = Image.new("RGB", (SIZE, SIZE), (128, 128, 255))
    base, tip = (SIZE * 0.5, SIZE * 0.99), (SIZE * (0.5 + rng.uniform(-0.05, 0.05)), SIZE * 0.3)
    ImageDraw.Draw(colour).line([base, tip], fill=(82, 62, 44, 255), width=14)
    spots = [(1.0, 0.0)] + [(0.12 + 0.88 * k / count, (-1) ** k) for k in range(count)]
    for t, side in sorted(spots):
        at = (base[0] + (tip[0] - base[0]) * t, base[1] + (tip[1] - base[1]) * t)
        angle = side * rng.uniform(35, 62) if side else rng.uniform(-8, 8)
        rgba, nmap = sprigs[rng.randrange(len(sprigs))]
        scale = sprig_px * rng.uniform(0.75, 1.1) * (1.15 - 0.4 * t) / max(rgba.size)
        size = (max(4, int(rgba.width * scale)), max(4, int(rgba.height * scale)))
        shade = rng.uniform(0.76, 1.1) * (0.72 + 0.28 * t)
        arr = np.asarray(rgba.resize(size, Image.LANCZOS), dtype=np.float32)
        arr[..., :3] *= shade
        sprig = Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA").rotate(angle, Image.BICUBIC, expand=True)
        snorm = turn_normal(nmap.resize(size, Image.LANCZOS), angle)
        r = math.radians(angle)
        stem = (size[1] / 2) * 0.9
        pos = (int(at[0] + math.sin(r) * stem * -1 * -1 - sprig.width / 2), int(at[1] - math.cos(r) * stem - sprig.height / 2))
        place(colour, normal, sprig, snorm, pos)
    return colour, normal


def bleed(rgba):
    """Spreads the leaves' colour into the empty card round them, so lossy compression and mipmaps don't pull a dark
    fringe into their edges."""
    arr = np.asarray(rgba, dtype=np.float32)
    a = arr[..., 3:] / 255.0
    rgb = arr[..., :3]
    for radius in (4, 16, 64):
        weight = Image.fromarray((a[..., 0] * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(radius))
        w = np.asarray(weight, dtype=np.float32)[..., None] / 255.0
        spread = np.dstack([np.asarray(Image.fromarray((rgb[..., c] * a[..., 0]).clip(0, 255).astype(np.uint8))
                                       .filter(ImageFilter.BoxBlur(radius)), dtype=np.float32) for c in range(3)])
        fill = spread / np.maximum(w, 1e-3)
        empty = a < 0.5
        rgb = np.where(empty & (w > 0.002), fill, rgb)
        a = np.maximum(a, (w > 0.002) * 0.5)
    arr[..., :3] = rgb
    return Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA")


def soften(colour, normal, reach):
    """Closes a spray's leaves into soft lobed masses: gaps narrower than `reach` pixels fill, the silhouette rounds
    off, and the colour inside flattens to a low-frequency shade keeping a third of each leaf's own light and dark."""
    alpha = colour.getchannel("A")
    blob = alpha.filter(ImageFilter.GaussianBlur(reach)).point(lambda a: 255 if a > 70 else 0)
    blob = blob.filter(ImageFilter.GaussianBlur(reach * 0.6)).point(lambda a: 255 if a > 150 else 0)
    blob = blob.filter(ImageFilter.GaussianBlur(2))
    arr = np.asarray(colour, dtype=np.float32)
    a = arr[..., 3:] / 255.0
    w = np.asarray(alpha.filter(ImageFilter.GaussianBlur(reach)), dtype=np.float32)[..., None] / 255.0
    smooth = np.dstack([np.asarray(Image.fromarray((arr[..., c] * a[..., 0]).clip(0, 255).astype(np.uint8))
                                   .filter(ImageFilter.GaussianBlur(reach)), dtype=np.float32) for c in range(3)])
    smooth = smooth / np.maximum(w, 1e-3)
    rgb = np.where(a > 0.5, smooth * 0.67 + arr[..., :3] * 0.33, smooth)
    # Each mass a little darker toward its middle, where the leaves shade each other.
    inner = np.asarray(blob.filter(ImageFilter.GaussianBlur(reach * 1.5)), dtype=np.float32)[..., None] / 255.0
    rgb *= 1.0 - 0.18 * inner
    out = np.dstack([rgb, np.asarray(blob, dtype=np.float32)])
    flat = Image.new("RGB", normal.size, (128, 128, 255))
    soft_normal = Image.blend(normal, flat, 0.6).filter(ImageFilter.GaussianBlur(reach * 0.3))
    return Image.fromarray(out.clip(0, 255).astype(np.uint8), "RGBA"), soft_normal


def tuft(seed, blades):
    """A grass tuft drawn blade by blade, no photograph: tapered blades fanning from a root, darker at the root and
    toward the back, lighter tips, a few straw ones; normals flat (the clump bends them)."""
    rng = random.Random(seed)
    colour = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(colour)
    root = (SIZE * 0.5, SIZE * 0.99)
    for k in range(blades):
        lean = rng.uniform(-0.28, 0.28)
        length = SIZE * rng.uniform(0.5, 0.95) * (1.0 - 0.35 * abs(lean))
        width = SIZE * rng.uniform(0.018, 0.03)
        start = (root[0] + rng.uniform(-0.1, 0.1) * SIZE, root[1])
        bend = rng.uniform(0.1, 0.3) * math.copysign(1, lean)
        pts_l, pts_r = [], []
        for i in range(9):
            t = i / 8
            x = start[0] + (lean + bend * t * t) * length * t * 0.8
            y = start[1] - length * t * (1 - 0.15 * t * abs(lean))
            half = width * (1 - t) ** 0.8 / 2
            pts_l.append((x - half, y))
            pts_r.append((x + half, y))
        back = k / blades
        straw = rng.random() < 0.08
        base = (150, 140, 70) if straw else (96 + int(40 * back), 140 + int(40 * back), 52 + int(14 * back))
        shade = rng.uniform(0.82, 1.1)
        draw.polygon(pts_l + pts_r[::-1], fill=tuple(int(c * shade) for c in base) + (255,))
    arr = np.asarray(colour, dtype=np.float32)
    ys = np.linspace(0, 1, SIZE)[:, None, None]
    arr[..., :3] *= 0.75 + 0.25 * (1 - ys) ** 0.7 + 0.15 * (1 - ys)
    return Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA"), Image.new("RGB", (SIZE, SIZE), (128, 128, 255))


def atlas(name, sprays):
    """Two sprays side by side; tree cards pick a half by their uv. Saved as WebP (alpha lossless): the GPU gets them
    block-compressed anyway, and they stay small in git."""
    colour_atlas = Image.new("RGBA", (SIZE * 2, SIZE), (0, 0, 0, 0))
    normal_atlas = Image.new("RGB", (SIZE * 2, SIZE), (128, 128, 255))
    for k, (colour, normal) in enumerate(sprays):
        colour_atlas.paste(colour, (k * SIZE, 0))
        normal_atlas.paste(normal, (k * SIZE, 0))
    bleed(colour_atlas).save(OUT / f"{name}_color.webp", quality=92, method=6, alpha_quality=100)
    normal_atlas.save(OUT / f"{name}_normal.webp", quality=92, method=6)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    leaves = load_leaves()
    print(f"{len(leaves)} leaves")
    atlas("broadleaf", [soften(*spray(leaves, 11, 62, 380, 1.25), 26), soften(*spray(leaves, 23, 50, 400, 1.0), 26)])
    sprigs = load_sprigs()
    print(f"{len(sprigs)} sprigs")
    atlas("conifer", [soften(*conifer_spray(sprigs, 5, 21, 860), 18), soften(*conifer_spray(sprigs, 9, 18, 900), 18)])
    atlas("tuft", [tuft(3, 70), tuft(8, 46)])


if __name__ == "__main__":
    main()
