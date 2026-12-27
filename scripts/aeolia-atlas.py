"""Draws the Aeolia design atlas from what AeoliaAtlasTests writes.

  ZEPHYR_ATLAS=/tmp/atlas swift test --filter AeoliaAtlas
  python3 scripts/aeolia-atlas.py /tmp/atlas            # map.png, roads.png, routes.png in that folder

Needs Pillow and numpy.
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

folder = Path(sys.argv[1])
atlas = json.loads((folder / "atlas.json").read_text())
nx, ny, step = atlas["nx"], atlas["ny"], atlas["step"]
min_x, min_y, max_x, max_y = atlas["extent"]
biomes = atlas["biomes"]
raw = np.fromfile(folder / "ground.f32", dtype=np.float32).reshape(ny, nx, 3 + len(biomes))
height, water, forest = raw[..., 0], raw[..., 1], raw[..., 2]
cover = raw[..., 3:]

PALETTE = {
    "meadow": (122, 150, 74), "polder": (150, 166, 82), "dunes": (196, 186, 136), "marsh": (128, 138, 96),
    "fields": (140, 152, 78), "heath": (160, 156, 96), "vineyard": (128, 112, 62), "forest": (88, 116, 60),
    "alpine": (140, 146, 110),
}
SURFACES = {0: (250, 250, 245), 1: (200, 200, 195), 2: (235, 130, 50), 3: (225, 200, 140), 4: (200, 70, 60),
            5: (150, 100, 60)}
SCALE = 2

base = np.zeros((ny, nx, 3), dtype=np.float32)
for b, name in enumerate(biomes):
    base += cover[..., b:b + 1] * np.array(PALETTE[name], dtype=np.float32)
# Fields read as parcels: a light chequer where the design farms.
yy, xx = np.mgrid[0:ny, 0:nx]
wx, wy = min_x + (xx + 0.5) * step, max_y - (yy + 0.5) * step
parcels = ((np.floor(wx / 70) + np.floor(wy / 210)) % 2) * 0.08 - 0.04
base *= 1 + parcels[..., None] * (cover[..., biomes.index("polder")] + cover[..., biomes.index("fields")])[..., None]
woods = np.array((52, 78, 40), dtype=np.float32)
base = base * (1 - forest[..., None] * 0.8) + woods * forest[..., None] * 0.8
rock = np.array((150, 146, 138), dtype=np.float32)
gy, gx = np.gradient(height, step)
slope = np.hypot(gx, gy)
rocky = np.clip((slope - 0.45) / 0.2, 0, 1) + np.clip((height - 1000) / 250, 0, 1)
base = base * (1 - np.clip(rocky, 0, 1)[..., None]) + rock * np.clip(rocky, 0, 1)[..., None]
snow = np.clip((height - 1280) / 100, 0, 1) * (slope < 0.6)
base = base * (1 - snow[..., None]) + np.array((245, 245, 250)) * snow[..., None]
sand = np.clip((3.0 - height) / 2.0, 0, 1) * (height > 0)
base = base * (1 - sand[..., None]) + np.array((214, 200, 160)) * sand[..., None]
# Hill shade from the north-west.
light = np.array([-0.6, 0.6, 0.55])
light /= np.linalg.norm(light)
nrm = np.dstack([-gx, gy, np.ones_like(gx)])
nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)
shade = np.clip(nrm @ light, 0, 1)
base *= (0.55 + 0.6 * shade)[..., None]
# Contours every 25 m, heavier every 100 m.
band = np.floor(np.maximum(height, 0) / 25)
edge = (band != np.roll(band, 1, 0)) | (band != np.roll(band, 1, 1))
major = edge & (np.floor(np.maximum(height, 0) / 100) != np.roll(np.floor(np.maximum(height, 0) / 100), 1, 0))
base[edge] *= 0.82
base[major] *= 0.75
sea = height < 0
depth = np.clip(-height / 30, 0, 1)
sea_color = np.array((60, 120, 150)) * (1 - depth[..., None]) + np.array((28, 72, 104)) * depth[..., None]
base[sea] = sea_color[sea]
fresh = (water > -900) & (water > height)
base[fresh] = (54, 104, 140)
img = Image.fromarray(np.clip(base, 0, 255).astype(np.uint8)).resize((nx * SCALE, ny * SCALE), Image.NEAREST)
draw = ImageDraw.Draw(img)
try:
    font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 13)
    small = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 10)
    title = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf", 15)
except OSError:
    font = small = title = ImageFont.load_default()


def px(x, y):
    return ((x - min_x) / step * SCALE, (max_y - y) / step * SCALE)


for road in atlas["roads"]:
    pts = [px(s[0], s[1]) for s in road["samples"]]
    width = 3 if road["halfWidth"] > 4 else 2
    draw.line(pts, fill=(30, 30, 30), width=width + 2)
    for a, b, surface in road["surfaces"]:
        i, j = int(a / 10), min(len(pts) - 1, int(b / 10) + 1)
        draw.line(pts[i:j + 1], fill=SURFACES.get(int(surface), (255, 255, 255)), width=width)
    for a, b in road["bridges"]:
        i, j = int(a / 10), min(len(pts) - 1, int(b / 10) + 1)
        draw.line(pts[i:j + 1], fill=(255, 60, 200), width=width + 3)
for mark in atlas["landmarks"]:
    x, y = px(mark["x"], mark["y"])
    color = (255, 230, 0) if mark["kind"] != "boat" else (255, 255, 255)
    draw.rectangle([x - 3, y - 3, x + 3, y + 3], fill=color, outline=(0, 0, 0))
    if mark["kind"] not in ("boat", "windmill") or mark["name"].startswith("First"):
        draw.text((x + 5, y - 6), mark["name"], fill=(255, 245, 160), font=small, stroke_width=2, stroke_fill=(0, 0, 0))
for j in atlas["junctions"]:
    x, y = px(j["x"], j["y"])
    draw.ellipse([x - 4, y - 4, x + 4, y + 4], fill=(20, 20, 20), outline=(255, 255, 255))
    draw.text((x + 6, y + 2), f'{j["name"]} {j["elevation"]:.0f} m', fill=(255, 255, 255), font=font, stroke_width=2,
              stroke_fill=(0, 0, 0))
img.save(folder / "map.png")

# Road profiles: the road's height (black) over the ground before it was cut in (green).
roads = atlas["roads"]
cols, w, h = 3, 520, 150
sheet = Image.new("RGB", (cols * w, math.ceil(len(roads) / cols) * h), (255, 255, 255))
d = ImageDraw.Draw(sheet)
for k, road in enumerate(roads):
    ox, oy = (k % cols) * w, (k // cols) * h
    elev = [s[2] for s in road["samples"]]
    ground = road["ground"]
    lo, hi = min(min(elev), min(ground)), max(max(elev), max(ground))
    hi = max(hi, lo + 20)
    n = len(elev)

    def p(i, v):
        return (ox + 10 + i / max(1, n - 1) * (w - 20), oy + h - 12 - (v - lo) / (hi - lo) * (h - 40))
    d.line([p(i, v) for i, v in enumerate(ground)], fill=(90, 160, 70), width=1)
    d.line([p(i, v) for i, v in enumerate(elev)], fill=(0, 0, 0), width=2)
    grades = [abs(elev[i + 1] - elev[i]) / 10 for i in range(n - 1)]
    steep = max(grades) if grades else 0
    d.text((ox + 10, oy + 4), f'{road["name"]}  {n * 10 / 1000:.1f} km  {lo:.0f}-{hi:.0f} m  max {steep * 100:.1f}%',
           fill=(0, 0, 0), font=font)
sheet.save(folder / "roads.png")

# Routes: name, style, length, gain and profile.
routes = atlas["routes"]
w, h = 780, 110
sheet = Image.new("RGB", (2 * w, math.ceil(len(routes) / 2) * h), (255, 255, 255))
d = ImageDraw.Draw(sheet)
for k, route in enumerate(routes):
    ox, oy = (k % 2) * w, (k // 2) * h
    elev = [p[2] for p in route["points"]]
    lo, hi = min(elev), max(max(elev), min(elev) + 30)
    n = len(elev)
    d.line([(ox + 10 + i / max(1, n - 1) * (w - 20), oy + h - 10 - (v - lo) / (hi - lo) * (h - 40)) for i, v in enumerate(elev)],
           fill=(40, 90, 160), width=2)
    for seg in route["segments"]:
        a = ox + 10 + seg["start"] / route["lengthM"] * (w - 20)
        b = ox + 10 + seg["end"] / route["lengthM"] * (w - 20)
        d.rectangle([a, oy + h - 8, b, oy + h - 4], fill=(220, 80, 40))
    d.text((ox + 10, oy + 4), f'{route["name"]} ({route["style"]})  {route["lengthM"] / 1000:.1f} km  +{route["gainM"]:.0f} m  '
           f'{lo:.0f}-{hi:.0f} m  climbs {len(route["climbs"])}', fill=(0, 0, 0), font=font)
sheet.save(folder / "routes.png")
print(folder / "map.png")
