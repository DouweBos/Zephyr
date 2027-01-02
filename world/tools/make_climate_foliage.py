#!/usr/bin/env python3
"""Draws the climates' leaf-spray cards, no photographs needed: `olive` (narrow grey-green leaves in opposite pairs,
a share turned to show their silver undersides) and `needles` (a stone pine's brush tufts of long paired needles).

Leaves gather in sprigs with gaps between them, dense enough inside that the renderer's box mips keep them past the
cut-off, so a crown stays fine-textured up close and solid at a distance. Leaf colour stays green-led or neutral (blue
never above green), as the leaf shader takes any other texel's own colour. Writes RGBA WebP (alpha = coverage), two
sprays side by side, into world/assets/generated/foliage. Needs Pillow and numpy.

    python3 -I world/tools/make_climate_foliage.py
"""
import math
import pathlib
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

WORLD = pathlib.Path(__file__).resolve().parent.parent
OUT = WORLD / "assets/generated/foliage"
SIZE = 2048
SS = 2  # drawn at twice the size, then halved, for clean thin edges


def jitter(rng, rgb, amount):
    k = rng.uniform(1 - amount, 1 + amount)
    return tuple(int(max(0, min(255, c * k))) for c in rgb)


def lance(draw, at, angle, length, width, fill, rib):
    """A lanceolate leaf from its stem `at`, pointing at `angle` (radians, 0 = up): widest a third of the way out."""
    ca, sa = math.cos(angle), math.sin(angle)
    left, right = [], []
    for k in range(13):
        t = k / 12
        half = width / 2 * math.sin(math.pi * t ** 0.75) * (1 - 0.15 * t)
        x, y = sa * length * t, -ca * length * t
        left.append((at[0] + x - ca * half, at[1] + y - sa * half))
        right.append((at[0] + x + ca * half, at[1] + y + sa * half))
    draw.polygon(left + right[::-1], fill=fill)
    tip = (at[0] + sa * length * 0.9, at[1] - ca * length * 0.9)
    draw.line([at, tip], fill=rib, width=max(1, int(width * 0.1)))


def olive_spray(seed, twigs_n):
    """An olive shoot: a twig up the card, side twigs off it, each carrying opposite pairs of narrow leaves angled
    forward and a tuft at its end. About two in five leaves show the pale, silvery underside."""
    rng = random.Random(seed)
    s = SIZE * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    base, tip = (s * 0.5, s * 0.99), (s * (0.5 + rng.uniform(-0.06, 0.06)), s * 0.2)
    twigs = [(base, tip)]
    for k in range(twigs_n):
        t = 0.22 + 0.7 * k / max(twigs_n - 1, 1) + rng.uniform(-0.03, 0.03)
        start = (base[0] + (tip[0] - base[0]) * t, base[1] + (tip[1] - base[1]) * t)
        side = -1 if k % 2 else 1
        length = s * rng.uniform(0.27, 0.34) * (1.2 - 0.55 * t)
        ang = side * math.radians(rng.uniform(45, 72))
        end = (start[0] + math.sin(ang) * length, start[1] - math.cos(ang) * length)
        twigs.append((start, end))
        # A shoot off each side twig, back toward the card's middle line.
        fork = (start[0] + (end[0] - start[0]) * 0.55, start[1] + (end[1] - start[1]) * 0.55)
        back = ang - side * math.radians(rng.uniform(40, 60))
        twigs.append((fork, (fork[0] + math.sin(back) * length * 0.55, fork[1] - math.cos(back) * length * 0.55)))
    for a, b in twigs:
        draw.line([a, b], fill=(92, 88, 78, 255), width=int(s * 0.004))
    top = (84, 97, 66)
    under = (150, 160, 146)
    leaf_len = s * 0.085
    for a, b in twigs:
        along = math.atan2(b[0] - a[0], -(b[1] - a[1]))
        n = int(math.dist(a, b) / (leaf_len * 0.24))
        for k in range(1, n + 1):
            t = k / n
            at = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
            for side in (-1, 1):
                if rng.random() < 0.06:
                    continue
                ang = along + side * math.radians(rng.uniform(28, 55))
                length = leaf_len * rng.uniform(0.75, 1.15) * (0.8 + 0.2 * t)
                silver = rng.random() < 0.4
                shade = 0.82 + 0.3 * (1 - at[1] / s)
                colour = jitter(rng, tuple(c * shade for c in (under if silver else top)), 0.1)
                rib = jitter(rng, (colour[0] + 14, colour[1] + 14, colour[2] + 8), 0.02)
                lance(draw, at, ang, length, length * rng.uniform(0.15, 0.19), colour + (255,), rib + (255,))
        # A tuft of young leaves at the twig's end, upright.
        for _ in range(5):
            ang = along + math.radians(rng.uniform(-30, 30))
            length = leaf_len * rng.uniform(0.6, 0.9)
            colour = jitter(rng, under if rng.random() < 0.5 else top, 0.08)
            lance(draw, b, ang, length, length * 0.17, colour + (255,), colour + (255,))
    return shaded(img)


def needle_tuft(draw, rng, at, reach, count, dark, light):
    """A brush of needles from one shoot tip, fanned up and out; each needle a slight curve, darker at its base."""
    for _ in range(count):
        ang = rng.gauss(0, 0.9)
        length = reach * rng.uniform(0.65, 1.0) * (1 - 0.18 * abs(ang))
        bend = rng.uniform(-0.15, 0.15)
        pts = []
        for k in range(6):
            t = k / 5
            a = ang + bend * t
            pts.append((at[0] + math.sin(a) * length * t, at[1] - math.cos(a) * length * t))
        w = max(2, int(reach * 0.012))
        for k in range(5):
            t = (k + 0.5) / 5
            c = tuple(int(dark[i] + (light[i] - dark[i]) * t ** 1.5) for i in range(3))
            draw.line([pts[k], pts[k + 1]], fill=jitter(rng, c, 0.08) + (255,), width=w)


def needle_spray(seed, shoots):
    """A stone pine's branch end: a bare twig forking into short shoots, each ending in a dense round brush of long
    needles (paired, 10-20 cm), the tufts packed into a flat mass as the parasol's outer layer is."""
    rng = random.Random(seed)
    s = SIZE * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    base = (s * 0.5, s * 0.99)
    dark, light = (34, 52, 26), (86, 108, 50)
    ends = []
    for k in range(shoots):
        u = (k + 0.5) / shoots
        end = (s * (0.2 + 0.6 * u + rng.uniform(-0.04, 0.04)), s * (0.3 + 0.3 * rng.random() + 0.1 * abs(u - 0.5) * 2))
        mid = (base[0] + (end[0] - base[0]) * 0.45, base[1] + (end[1] - base[1]) * 0.6)
        draw.line([base, mid, end], fill=(110, 76, 52, 255), width=int(s * 0.006), joint="curve")
        ends.append(end)
    # Back tufts first, darker, so the front ones read over them.
    for pass_, tone in ((0, 0.72), (1, 1.0)):
        for end in ends:
            at = (end[0] + rng.uniform(-0.03, 0.03) * s, end[1] + (0.05 * s if pass_ == 0 else 0))
            needle_tuft(draw, rng, at, s * rng.uniform(0.22, 0.27), 230,
                        tuple(int(c * tone) for c in dark), tuple(int(c * tone) for c in light))
    return shaded(img)


def shaded(img):
    """Halved to the card's size, with a soft shadow under each layer's edges so the sprig reads as depth."""
    img = img.resize((SIZE, SIZE), Image.LANCZOS)
    alpha = img.getchannel("A")
    shadow = np.asarray(alpha.filter(ImageFilter.GaussianBlur(SIZE / 160)), dtype=np.float32) / 255.0
    arr = np.asarray(img, dtype=np.float32)
    arr[..., :3] *= (1.0 - 0.22 * shadow)[..., None] * 1.12
    return Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA")


def bleed(rgba):
    """Spreads the leaves' colour into the empty card round them, so compression and mips don't pull a dark fringe in."""
    arr = np.asarray(rgba, dtype=np.float32)
    a = arr[..., 3] / 255.0
    rgb = arr[..., :3]
    for radius in (4, 16, 64):
        w = np.asarray(Image.fromarray((a * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(radius)), dtype=np.float32)[..., None] / 255.0
        spread = np.dstack([np.asarray(Image.fromarray((rgb[..., c] * a).clip(0, 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(radius)),
                                       dtype=np.float32) for c in range(3)])
        fill = spread / np.maximum(w, 1e-3)
        empty = (a < 0.5)[..., None]
        rgb = np.where(empty & (w > 0.002), fill, rgb)
        a = np.maximum(a, (w[..., 0] > 0.002) * 0.5)
    arr[..., :3] = rgb
    return Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA")


def atlas(name, sprays):
    out = Image.new("RGBA", (SIZE * 2, SIZE), (0, 0, 0, 0))
    for k, spray in enumerate(sprays):
        out.paste(spray, (k * SIZE, 0))
    bleed(out).save(OUT / f"{name}_color.webp", quality=92, method=6, alpha_quality=100)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    atlas("olive", [olive_spray(3, 9), olive_spray(8, 8)])
    atlas("needles", [needle_spray(5, 7), needle_spray(12, 6)])


if __name__ == "__main__":
    main()
