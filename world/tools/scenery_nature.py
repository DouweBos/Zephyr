# Nature for make_scenery.py: boulders, the vineyards' rows, reed clumps and tussocks, marsh pools, the Stelvio's
# seracs and its ploughed snow wall.
import math
import random

from scenery_kit import Model, Piece, cuboid, ellipsoid, facing, loft, lumps, v3


def facets(center, radii, seed, rings=3, segments=6):
    """A block cut in a few big flat faces, so it reads as lit and shadowed planes rather than a lumpy blob: a coarse
    jittered ellipsoid, flat shaded, its top sliced off level and its sides leaning."""
    rng = random.Random(seed)
    piece = ellipsoid(center, radii, rings, segments, lambda u: rng.uniform(-0.2, 0.2))
    piece.smooth = False
    top = center[1] + radii[1] * 0.6
    lean = rng.uniform(-0.25, 0.25)
    for p in piece.points:
        p.y = min(p.y, top)
        p.x += (p.y - center[1]) * lean
    return piece


def rock(variant):
    """An outcrop of faceted blocks, a big one and smaller ones leaning on it, inside the old boulder's footprint."""
    m = Model()
    v = variant
    rx, ry, rz = 1.4 + v * 0.3, 0.9 + v * 0.2, 1.1
    m.add("rock", facets((0, -0.1, 0), (rx, ry * 1.1, rz), v * 7 + 1))
    m.add("rock", facets((rx * 0.75, -0.25, rz * 0.4), (rx * 0.5, ry * 0.75, rz * 0.55), v * 7 + 2, 3, 6))
    if v != 1:
        m.add("rock", facets((-rx * 0.8, -0.3, -rz * 0.35), (rx * 0.4, ry * 0.6, rz * 0.5), v * 7 + 3, 3, 5))
    return m


def canopy(lobes, middle, per_square_metre, size, seed):
    """Leaf-cluster cards over ellipsoid lobes (center, radii, tint), shaded as one ball round `middle`. A card's uv
    packs its corner with its tint and height up the canopy, as the foliage shader reads them."""
    piece = Piece()
    rng = random.Random(seed)
    middle = v3(*middle)
    low = min(c[1] - r[1] for c, r, _ in lobes)
    high = max(c[1] + r[1] for c, r, _ in lobes)
    for centre, r, tint in lobes:
        p = 1.6
        area = 4 * math.pi * (((r[0] * r[1]) ** p + (r[1] * r[2]) ** p + (r[0] * r[2]) ** p) / 3) ** (1 / p)
        for _ in range(int(area * per_square_metre)):
            z, a = rng.uniform(-1, 1), rng.uniform(0, 2 * math.pi)
            s = math.sqrt(1 - z * z)
            d = v3(s * math.cos(a), z, s * math.sin(a))
            spot = v3(*centre) + v3(d.x * r[0], d.y * r[1], d.z * r[2]) * rng.uniform(0.78, 1.04)
            t = min(1, max(0, tint + rng.uniform(-0.25, 0.25)))
            height = (spot.y - low) / max(high - low, 0.01)
            card(piece, spot, d, rng.uniform(*size), rng.uniform(0, 2 * math.pi), t, height)
    return piece


def card(piece, centre, face, size, roll, tint, height):
    """A square card roughly facing `face`, wound both ways so it shows from behind."""
    helper = v3(1, 0, 0) if abs(face.y) > 0.9 else v3(0, 1, 0)
    u0 = helper.cross(face).normalized()
    v0 = face.cross(u0)
    c, s = math.cos(roll), math.sin(roll)
    u, v = (u0 * c + v0 * s) * size / 2, (v0 * c - u0 * s) * size / 2
    t, h = int(tint * 7.99) * 2.0, int(height * 7.99) * 2.0
    corners = [centre - u - v, centre + u - v, centre + u + v, centre - u + v]
    ids = [piece.vertex(p, (t + (1 if k in (1, 2) else 0), h + (1 if k >= 2 else 0))) for k, p in enumerate(corners)]
    for a, b, cc in ((0, 1, 2), (0, 2, 3), (0, 2, 1), (0, 3, 2)):
        piece.triangle(ids[a], ids[b], ids[cc])


def vine_block(density=8.0, canes=True):
    """A 10 m square of vineyard: four rows 2.5 m apart on the world's 1.25 m offset, posts every 5 m carrying two
    wires, and a vine every 1.25 m, its gnarled stem bare under a leafy head."""
    m = Model()
    for row in range(4):
        z = row * 2.5 - 3.75
        for post in (-2.5, 2.5):
            m.add("timber", cuboid((post, 0.75, z), (0.08, 1.7, 0.08)))
        for wire in (0.78, 1.3):
            m.add("iron", cuboid((0, wire, z), (10, 0.012, 0.012)))
        for vine in range(8):
            x = vine * 1.25 - 4.375
            lean = ((vine * 5 + row * 3) % 7) / 7 - 0.5
            m.add("timber", loft([v3(x, -0.1, z), v3(x + lean * 0.08, 0.45, z + lean * 0.05), v3(x, 0.78, z)], [0.045, 0.035, 0.03], 4))
            if canes:
                m.add("timber", loft([v3(x - 0.45, 0.8, z), v3(x + 0.45, 0.8, z)], [0.018, 0.018], 3))
            head = (x + lean * 0.1, 1.12, z)
            m.add("leaves", canopy([(head, (0.48, 0.32, 0.24), 0.6 + lean * 0.4)], (head[0], head[1] - 0.2, z), density, (0.32, 0.5), row * 8 + vine + 1))
    return m


def vine_rows():
    """The vineyard far off: each row a leafy ridge on its posts."""
    m = Model()
    for row in range(4):
        z = row * 2.5 - 3.75
        m.add("leaves", facing([v3(-5, 0.75, z - 0.3), v3(5, 0.75, z - 0.3), v3(5, 1.4, z), v3(-5, 1.4, z)], (0, 0.3, -0.65)))
        m.add("leaves", facing([v3(-5, 0.75, z + 0.3), v3(5, 0.75, z + 0.3), v3(5, 1.4, z), v3(-5, 1.4, z)], (0, 0.3, 0.65)))
        for post in (-2.5, 2.5):
            m.add("timber", cuboid((post, 0.4, z), (0.08, 0.8, 0.08)))
    return m


def tussock(blades, height, spread):
    m = Model()
    for b in range(blades):
        a = b * 2.4
        r = spread * (0.3 + 0.7 * ((b * 7) % 5) / 4)
        foot = v3(math.cos(a) * r * 0.3, -0.1, math.sin(a) * r * 0.3)
        tip = v3(math.cos(a) * r, height * (0.75 + 0.25 * ((b * 3) % 4) / 3), math.sin(a) * r)
        m.add("foliage", loft([foot, (foot + tip) / 2 + v3(0, 0.1, 0), tip], [(0.05, 0.02), (0.035, 0.015), (0.005, 0.005)], 3))
    return m


def marram(blades=22, height=0.85, spread=0.75):
    """A dune or marsh grass tussock: a dense fountain of leaves arching out from a tight foot, the outer ones bowed
    over toward the sand, so it reads as one soft mass rather than a few spikes."""
    m = Model()
    for b in range(blades):
        a = b * 2.39996
        out = (b + 0.5) / blades
        r = spread * (0.35 + 0.65 * out) * (0.85 + 0.3 * ((b * 7) % 5) / 4)
        h = height * (1.0 - 0.45 * out) * (0.8 + 0.2 * ((b * 3) % 4) / 3)
        d = v3(math.cos(a), 0, math.sin(a))
        foot = d * (0.08 * out) + v3(0, -0.08, 0)
        mid = d * (r * 0.45) + v3(0, h * 0.85, 0)
        tip = d * r + v3(0, h * (0.95 - 0.55 * out), 0)
        m.add("marram", loft([foot, mid, tip], [(0.045, 0.012), (0.034, 0.01), (0.006, 0.004)], 3))
    return m


def pool(radius):
    """Still water lying in the marsh: a dark mirror the sky shows in."""
    m = Model()
    m.add("glass", ellipsoid((0, 0, 0), (radius, 0.03, radius * 0.65), 3, 14))
    return m


def serac(lean, tall):
    """A metre-wide leaning block of ice broken at its top, placed scaled up."""
    m = Model()
    m.add("paint", loft([v3(0, 0, 0), v3(lean, tall, lean * 0.5)], [(0.6, 0.45), (0.38, 0.3)], 5))
    m.add("paint", loft([v3(0.35, 0, 0.3), v3(0.35 - lean, tall * 0.6, 0.4)], [(0.35, 0.3), (0.22, 0.2)], 4))
    return m


def snow_wall():
    """4 m of ploughed snow wall a metre high (placed stretched to its height): a sheer cut face toward the road at -z,
    a rounded crest and its back running 4.6 m down into the snowfield."""
    profile = [(0, -0.4), (0, 0.8), (0.06, 0.9), (0.2, 0.97), (0.45, 1.0), (0.8, 0.97), (1.3, 0.86), (2.0, 0.64),
               (2.9, 0.36), (3.8, 0.08), (4.6, -0.4)]  # (z, y)
    half = 2.0
    face, crest = Piece(), Piece(smooth=True)
    ids = [face.vertex(p) for p in (v3(-half, -0.4, 0), v3(-half, 0.8, 0), v3(half, 0.8, 0), v3(half, -0.4, 0))]
    face.triangle(ids[0], ids[1], ids[2])
    face.triangle(ids[0], ids[2], ids[3])
    top = profile[1:]
    left = [crest.vertex(v3(-half, y, z)) for z, y in top]
    right = [crest.vertex(v3(half, y, z)) for z, y in top]
    for k in range(len(top) - 1):
        crest.triangle(left[k], left[k + 1], right[k + 1])
        crest.triangle(left[k], right[k + 1], right[k])
    m = Model()
    m.add("paint", face)
    m.add("paint", crest)
    for end in (-1, 1):
        cap = Piece()
        ids = [cap.vertex(v3(end * half, y, z)) for z, y in profile]
        for k in range(1, len(ids) - 1):
            cap.triangle(ids[0], ids[k], ids[k + 1]) if end > 0 else cap.triangle(ids[0], ids[k + 1], ids[k])
        m.add("paint", cap)
    return m


MODELS = (
    [("nature", f"rock_{k}", f"rock-{k}", f"Boulder {k + 1}", lambda k=k: rock(k)) for k in range(3)]
    + [("nature", "vineyard", "vineBlock-0", "Vineyard rows", vine_block,
        {"mid": lambda: vine_block(density=4.0, canes=False), "far": vine_rows}),
       ("nature", "reeds", "tussock-0", "Reed clump", lambda: tussock(26, 2.1, 1.1)),
       ("nature", "tussock", "tussock-1", "Tussock", marram, {"mid": lambda: marram(11), "far": lambda: marram(5)})]
    + [("nature", f"pool_{n}", f"pool-{k}", f"Marsh pool, {n}", lambda r=r: pool(r)) for k, (n, r) in enumerate([("small", 3.0), ("medium", 4.5), ("large", 6.0)])]
    + [("nature", f"serac_{k}", f"serac-{k}", f"Serac {k + 1}", lambda a=a: serac(*a)) for k, a in enumerate([(0.15, 1.4), (-0.25, 1.0), (0.3, 0.7)])]
    + [("nature", "snow_wall", "snowBank-0", "Ploughed snow wall", snow_wall)]
)
