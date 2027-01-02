# Gravel tracks' furniture for make_scenery.py (spec/composites/aeolia-world-design.md, Track scenery): a five-bar
# field gate, a cattle grid, a ford, trail signposts, a fire-road barrier and cairns. Every model's x runs along the
# track, z across it (+z away from the track for what stands beside it, downstream for the ford), y up from the ground.
import math
import random

from mathutils import Vector

import buildings_kit
from scenery_kit import Model, Piece, at, cuboid, facing, loft, tube, turn, v3

# The ford's sheet of water, drawn by the world's water shader (modelled.rs maps it).
# The ford's sheet of water, drawn by the world's water shader (modelled.rs maps it).
buildings_kit.MATERIALS.update({"water": ((0.2, 0.3, 0.32), 0.05)})
Y = (0, 1, 0)


def leaf(m, sides, far=False):
    """A galvanised five-bar gate's leaf, hinge stile at the origin running out 3.55 m along +x: bars closer at the
    foot, a heavier top rail, a diagonal brace up from the hinge foot and a middle stile."""
    length = 3.55
    if far:
        for y, h in ((1.18, 0.07), (0.7, 0.05), (0.3, 0.05)):
            m.add("steel", cuboid((length / 2, y, 0), (length, h, 0.05)))
        for x in (0.02, length - 0.03):
            m.add("steel", cuboid((x, 0.68, 0), (0.06, 1.1, 0.06)))
        return
    for x in (0.0, length - 0.05):
        m.add("steel", tube((x, 0.12, 0), (x, 1.24, 0), 0.03, sides))
    for y in (0.2, 0.38, 0.58, 0.82):
        m.add("steel", tube((0, y, 0), (length - 0.05, y, 0), 0.021, sides))
    m.add("steel", tube((0, 1.18, 0), (length - 0.05, 1.18, 0), 0.032, sides))
    m.add("steel", tube((0, 0.2, 0), (1.75, 1.18, 0), 0.02, sides))
    m.add("steel", tube((1.75, 0.2, 0), (1.75, 1.18, 0), 0.02, sides))
    # The latch's spring bolt and the hinge straps' eyes round the hinge post's pins.
    m.add("iron", cuboid((length - 0.14, 1.0, 0), (0.2, 0.06, 0.05)))
    for y in (0.3, 1.1):
        m.add("iron", cuboid((-0.06, y, 0), (0.12, 0.05, 0.05)))


def post(m, x, width, top, z=0.0, foot=-0.45):
    """A sawn timber post with its top cut to a shallow pyramid to shed rain."""
    m.add("timber", cuboid((x, (top + foot) / 2, z), (width, top - foot, width)))
    h = width / 2
    peak = v3(x, top + 0.06, z)
    corners = [v3(x - h, top, z - h), v3(x + h, top, z - h), v3(x + h, top, z + h), v3(x - h, top, z + h)]
    for a, b in zip(corners, corners[1:] + corners[:1]):
        mid = (a + b) / 2
        m.add("timber", facing([a, b, peak], Vector((mid.x - x, 0.4, mid.z - z))))


def field_gate(open_, level=2):
    """A galvanised farm gate 3.55 m wide hung on a timber hinge post (-x) and shutting on a latch post (+x), the
    gateway along x; open, it's swung 90 degrees away from the track, into the field (+z)."""
    m = Model()
    post(m, -1.95, 0.2, 1.45)
    post(m, 1.9, 0.18, 1.35)
    if level == 2:
        for y in (0.3, 1.1):
            m.add("iron", tube((-1.85, y, 0), (-1.8, y, 0), 0.025, 6))
        m.add("iron", cuboid((1.8, 1.0, 0), (0.04, 0.12, 0.1)))
    gate = Model()
    leaf(gate, 6 if level == 2 else 4, far=level == 0)
    m.merge(gate, at(turn(-math.pi / 2 if open_ else 0.0, Y), (-1.8, 0, 0)))
    return m


def cattle_grid(level=2):
    """A steel grid across a track, 3.6 m across (z) and 2.4 m along it (x): round bars across the track over a dark
    pit, on three bearers, kerbs either end level with the road, a galvanised wing fence each side."""
    m = Model()
    half_x, half_z, depth = 1.2, 1.8, 0.3
    # The pit: its dark floor and walls under the bars.
    m.add("iron", facing([v3(-half_x, -depth, -half_z), v3(half_x, -depth, -half_z), v3(half_x, -depth, half_z),
                          v3(-half_x, -depth, half_z)], Y))
    for s in (-1, 1):
        m.add("iron", facing([v3(-half_x, -depth, s * half_z), v3(half_x, -depth, s * half_z), v3(half_x, 0, s * half_z),
                              v3(-half_x, 0, s * half_z)], (0, 0, -s)))
        m.add("iron", facing([v3(s * half_x, -depth, -half_z), v3(s * half_x, -depth, half_z), v3(s * half_x, 0, half_z),
                              v3(s * half_x, 0, -half_z)], (-s, 0, 0)))
    # Kerbs: beams either end and cheeks down each side, a few cm proud of the road as the bars are, so it never
    # covers them.
    for s in (-1, 1):
        m.add("rock", cuboid((s * (half_x + 0.15), -0.155, 0), (0.3, 0.37, 2 * half_z + 0.6)))
        m.add("rock", cuboid((0, -0.155, s * (half_z + 0.15)), (2 * half_x, 0.37, 0.3)))
    # Far off, fewer and fatter bars keep the grid's striped grey over the dark pit.
    bars, radius = (17, 0.035) if level else (9, 0.06)
    for k in range(bars):
        x = -half_x + 0.1 + k * (2 * half_x - 0.2) / (bars - 1)
        m.add("steel", tube((x, 0.02 - radius, -half_z), (x, 0.02 - radius, half_z), radius, [4, 4, 6][level]))
    if level:
        for z in (-1.2, 0.0, 1.2):
            m.add("iron", cuboid((0, -0.15, z), (2 * half_x, 0.16, 0.1)))
    # Wing fences: a galvanised hurdle along each side of the grid between two posts.
    for s in (-1, 1):
        z = s * (half_z + 0.45)
        for x in (-half_x - 0.1, half_x + 0.1):
            m.add("steel", tube((x, -0.25, z), (x, 1.1, z), 0.04 if level else 0.05, 6 if level == 2 else 4))
        rails = (0.35, 0.7, 1.05) if level else (0.7, 1.05)
        for y in rails:
            if level:
                m.add("steel", tube((-half_x - 0.1, y, z), (half_x + 0.1, y, z), 0.022, 6 if level == 2 else 4))
            else:
                m.add("steel", cuboid((0, y, z), (2 * half_x + 0.2, 0.05, 0.05)))
    return m


def bed_height(x, z):
    """The ford's bed: level with the track at both ends (x = +-2.5), dipping 0.16 m over its middle 1.6 m, a little
    uneven."""
    t = min(1.0, max(0.0, (abs(x) - 0.8) / 1.7))
    dip = 1 - t * t * (3 - 2 * t)
    return -0.16 * dip + 0.012 * math.sin(x * 3.1 + z * 1.7) * dip


def ford(level=2):
    """A track's dip through a brook, 5 m along (x) and 5 m across (z), the brook running down +z: a pale stone bed,
    a sheet of water about 0.1 m deep over its middle, flat stepping stones downstream of the ridden 3.6 m and larger
    stones at the brook's banks. Nothing stands over 0.15 m above the ground on the ridden width (|z| < 1.8)."""
    m = Model()
    half = 2.5
    n = 12 if level == 2 else (6 if level == 1 else 2)
    bed = Piece(smooth=True)
    ids = {}
    for i in range(n + 1):
        for j in range(n + 1):
            x, z = -half + 2 * half * i / n, -half + 2 * half * j / n
            ids[i, j] = bed.vertex(v3(x, bed_height(x, z), z))
    for i in range(n):
        for j in range(n):
            a, b, c, d = ids[i, j], ids[i + 1, j], ids[i + 1, j + 1], ids[i, j + 1]
            bed.triangle(a, c, b)
            bed.triangle(a, d, c)
    m.add("rock", bed)
    # Its sides where the brook's bed carries on beyond the crossing, so it never shows hollow from the bank.
    for s in (-1, 1):
        rim = [v3(-half + 2 * half * i / n, bed_height(-half + 2 * half * i / n, s * half), s * half) for i in range(n + 1)]
        for a, b in zip(rim, rim[1:]):
            m.add("rock", facing([a, b, v3(b.x, -0.25, b.z), v3(a.x, -0.25, a.z)], (0, 0, s)))
    # The water: flat, 0.09 m deep at the middle, meeting the bed where it rises at either end. Uvs of zero tell the
    # water shader it has no current of its own.
    water = Piece()
    w = [water.vertex(p, (0.0, 0.0)) for p in (v3(-1.75, -0.07, -half), v3(1.75, -0.07, -half), v3(1.75, -0.07, half),
                                               v3(-1.75, -0.07, half))]
    water.triangle(w[0], w[2], w[1])
    water.triangle(w[0], w[3], w[2])
    m.add("water", water)
    if level == 0:
        return m
    rng = random.Random(11)
    # Cobbles worn into the bed across the ridden width, barely proud of it.
    if level == 2:
        for _ in range(38):
            x, z = rng.uniform(-2.3, 2.3), rng.uniform(-2.4, 2.4)
            r = rng.uniform(0.09, 0.16)
            y = bed_height(x, z)
            m.add("rock", slab((x, y, z), r, r * rng.uniform(0.7, 1.1), 0.05, rng.randrange(1000), 6))
    # Stepping stones downstream, flat-topped slabs standing clear of the water.
    for k in range(8):
        x = -1.95 + k * 0.56 + rng.uniform(-0.05, 0.05)
        z = 2.2 + rng.uniform(-0.06, 0.06)
        top = 0.08 + rng.uniform(-0.02, 0.02)
        base = bed_height(x, z) - 0.05
        m.add("rock", slab((x, (top + base) / 2, z), 0.22 + rng.uniform(-0.03, 0.03), 0.19 + rng.uniform(-0.03, 0.03),
                           top - base, 40 + k, 7 if level == 2 else 5))
    # Larger stones at the brook's banks, clear of the track.
    for x, z, r, h in ((-2.2, -2.45, 0.42, 0.34), (2.3, -2.35, 0.34, 0.26), (-1.3, -2.55, 0.26, 0.18),
                       (2.35, 2.55, 0.4, 0.3), (-2.45, 2.5, 0.3, 0.24), (0.9, -2.6, 0.22, 0.14)):
        m.add("rock", slab((x, bed_height(x, z) + h * 0.3, z), r, r * 0.8, h, int(x * 10 + z * 100), 8 if level == 2 else 5))
    return m


def finger(m, angle, y, length, level):
    """A pale finger board pointing out from the post along `angle` (radians from +x toward +z), its end cut to a
    point."""
    t, h, root = 0.035, 0.15, 0.03
    board = Model()
    tip = length * 0.88
    outline = [(root, -h / 2), (tip, -h / 2), (length, 0.0), (tip, h / 2), (root, h / 2)]
    for s in (-1, 1):
        board.add("thatch", facing([v3(x, yy, s * t / 2) for x, yy in outline], (0, 0, s)))
    for (xa, ya), (xb, yb) in zip(outline, outline[1:] + outline[:1]):
        mid = Vector(((xa + xb) / 2 - length / 2, (ya + yb) / 2, 0))
        normal = (yb - ya, -(xb - xa), 0)
        if Vector(normal).dot(mid) < 0:
            normal = (-normal[0], -normal[1], 0)
        board.add("thatch", facing([v3(xa, ya, -t / 2), v3(xb, yb, -t / 2), v3(xb, yb, t / 2), v3(xa, ya, t / 2)], normal))
    if level == 2:
        # The trail's yellow waymark band near the tip.
        board.add("paintYellow", cuboid((tip - 0.1, 0, 0), (0.06, h * 0.7, t + 0.006)))
    m.merge(board, at(turn(-angle, Y), (0, y, 0)))


def waymark(m, top, width, band_top, band=0.12):
    """A square timber post `top` high with a trail's yellow band wrapped round it just below its top."""
    post(m, 0.0, width, top, foot=-0.4)
    m.add("paintYellow", cuboid((0, band_top - band / 2, 0), (width + 0.008, band, width + 0.008)))


def trail_sign(level=2):
    """A 2.2 m fingerpost at a track junction: three finger boards pointing different ways under a yellow waymark
    band, the post at the origin."""
    m = Model()
    if level == 0:
        m.add("timber", cuboid((0, 0.9, 0), (0.13, 2.6, 0.13)))
        m.add("thatch", cuboid((0.36, 1.88, 0), (0.6, 0.15, 0.04)))
        m.add("thatch", cuboid((0.34, 1.6, 0), (0.56, 0.15, 0.04)), at(turn(math.radians(-170), Y), (0, 0, 0)))
        return m
    waymark(m, 2.2, 0.13, 2.12)
    finger(m, 0.0, 1.88, 0.72, level)
    finger(m, math.radians(135), 1.7, 0.68, level)
    finger(m, math.radians(250), 1.52, 0.62, level)
    return m


def waymark_post(level=2):
    """A 1.2 m waymark post with its yellow band."""
    m = Model()
    if level == 0:
        m.add("timber", cuboid((0, 0.4, 0), (0.11, 1.6, 0.11)))
        m.add("paintYellow", cuboid((0, 1.06, 0), (0.12, 0.12, 0.12)))
        return m
    waymark(m, 1.2, 0.11, 1.12)
    return m


def fire_barrier(level=2):
    """A fire road's swing barrier, open: a galvanised pivot post (-x) with its red and white arm swung round along
    the road, beside it, its counterweight behind the pivot and its tip resting in the fork of a rest post (+x)."""
    m = Model()
    pivot, tip, arm_y, arm = -2.0, 2.0, 0.95, 0.09
    # The pivot post on its footing, a collar the arm turns on.
    m.add("rock", cuboid((pivot, -0.1, 0), (0.45, 0.2, 0.45)))
    m.add("steel", cuboid((pivot, (arm_y - 0.1 - 0.3) / 2, 0), (0.12, arm_y - 0.1 + 0.3, 0.12)))
    m.add("iron", tube((pivot, arm_y - 0.1, 0), (pivot, arm_y + 0.08, 0), 0.085, 8 if level else 4))
    # The arm in 0.5 m bands of red and white.
    bands = 8
    if level:
        for k in range(bands):
            x0 = pivot + k * (tip - pivot) / bands
            paint = "climbPaint" if k % 2 == 0 else "paint"
            m.add(paint, cuboid((x0 + (tip - pivot) / bands / 2, arm_y, 0), ((tip - pivot) / bands, arm, arm)))
    else:
        for k in range(0, bands, 2):
            m.add("climbPaint", cuboid((pivot + (k + 0.5) * 0.5, arm_y, 0), (0.5, arm, arm)))
            m.add("paint", cuboid((pivot + (k + 1.5) * 0.5, arm_y, 0), (0.5, arm, arm)))
    # The counterweight: a painted box on the arm's tail.
    m.add("climbPaint", cuboid((pivot - 0.42, arm_y - 0.02, 0), (0.5, 0.3, 0.2)))
    m.add("steel", cuboid((pivot - 0.12, arm_y, 0), (0.2, arm, arm)))
    # The rest post with its fork, and a padlock's hasp.
    rest = tip - 0.2
    m.add("rock", cuboid((rest, -0.1, 0), (0.35, 0.2, 0.35)))
    m.add("steel", cuboid((rest, (arm_y - arm / 2 - 0.3) / 2, 0), (0.1, arm_y - arm / 2 + 0.3, 0.1)))
    for s in (-1, 1):
        m.add("steel", cuboid((rest, arm_y, s * (arm / 2 + 0.02)), (0.08, 0.14, 0.03)))
    if level == 2:
        m.add("iron", cuboid((rest, arm_y - 0.14, arm / 2 + 0.05), (0.05, 0.08, 0.03)))
        # A red and white disc hung from the arm's middle, as on forestry barriers.
        m.add("paint", loft([v3(0.0, arm_y - 0.24, -0.012), v3(0.0, arm_y - 0.24, 0.012)], [0.18, 0.18], 14, up=(1, 0, 0)))
        m.add("climbPaint", loft([v3(0.0, arm_y - 0.24, -0.016), v3(0.0, arm_y - 0.24, 0.016)], [0.12, 0.12], 14, up=(1, 0, 0)))
        m.add("iron", cuboid((0.0, arm_y - 0.1, 0), (0.02, 0.06, 0.01)))
    return m


def slab(center, length, depth, thick, seed, sides=8, droop=0.0):
    """A flat field stone: an irregular outline, chamfered above and below, flat shaded; `droop` lowers its +z edge."""
    rng = random.Random(seed)
    cx, cy, cz = center
    piece = Piece()
    outline = [(a, 1 + rng.uniform(-0.14, 0.12)) for a in (k / sides * 2 * math.pi + rng.uniform(-0.2, 0.2) for k in range(sides))]
    rings = []
    for dy, grow in ((-thick / 2, 0.8), (-thick * 0.05, 1.0), (thick / 2, 0.78 + rng.uniform(-0.05, 0.05))):
        ring = []
        for a, r in outline:
            x, z = math.cos(a) * length * r * grow, math.sin(a) * depth * r * grow
            ring.append(piece.vertex(v3(cx + x, cy + dy - droop * z / max(depth, 1e-3), cz + z)))
        rings.append(ring)
    for lo, hi in zip(rings, rings[1:]):
        for k in range(sides):
            a, b, c, d = lo[k], lo[(k + 1) % sides], hi[(k + 1) % sides], hi[k]
            piece.triangle(a, c, b)
            piece.triangle(a, d, c)
    for k in range(1, sides - 1):
        piece.triangle(rings[-1][0], rings[-1][k + 1], rings[-1][k])
        piece.triangle(rings[0][0], rings[0][k], rings[0][k + 1])
    return piece


def cairn(variant, level=2):
    """A dry pile of flat grey stones: a broad cone (0), a squat mound (1) or a tall slender pillar (2), laid in
    courses of slabs round a packed core, each course drooping outward to shed rain, smaller toward a capstone."""
    height, base, power = [(1.1, 0.62, 0.9), (0.9, 0.78, 1.6), (1.3, 0.4, 0.55)][variant]
    rng = random.Random(variant * 31 + 5)
    m = Model()
    if level == 0:
        # Deep, overlapping tiers, so far off it reads as one tapering pile rather than stacked discs.
        tiers = 6
        for k in range(tiers):
            t = (k + 0.5) / tiers
            r = base * (1 - t) ** power + 0.1
            m.add("rock", slab((0, height * t, 0), r, r * 0.92, height / tiers * 1.9, variant * 9 + k, 6))
        return m
    sides = 8 if level == 2 else 5
    y, course = 0.0, 0
    while y < height - 0.1:
        t = y / height
        r = base * (1 - t) ** power + 0.09
        thick = rng.uniform(0.09, 0.14)
        length = rng.uniform(0.17, 0.24) if level == 2 else 0.26
        depth = min(r * 0.55, rng.uniform(0.15, 0.2))
        ring = max(0.0, r - depth)
        count = max(1, math.ceil(2 * math.pi * ring / (length * 1.7))) if ring > 0.08 else 1
        spin = rng.uniform(0, 2 * math.pi)
        cy = y + thick / 2
        for k in range(count):
            a = spin + (k + rng.uniform(-0.15, 0.15)) / count * 2 * math.pi
            d = ring if count > 1 else 0.0
            size = (2 * math.pi * ring / count * 0.62 if count > 1 else r) * rng.uniform(0.95, 1.15)
            stone = slab((0, 0, 0), max(size, length * 0.7), depth if count > 1 else r * 0.9, thick,
                         variant * 1000 + course * 40 + k, sides, droop=0.025 if count > 1 else 0.0)
            place = at(turn(-a - math.pi / 2, Y) @ turn(rng.uniform(-0.06, 0.06), (1, 0, 0)),
                       (math.cos(a) * d, cy, math.sin(a) * d))
            m.add("rock", stone, place)
        if count > 1:
            # The packed core behind the face, so no light shows through between the slabs.
            m.add("rock", slab((0, cy, 0), ring * 0.95, ring * 0.9, thick * 0.9, variant * 1000 + course * 40 + 39, 5))
        y += thick * 0.9
        course += 1
    m.add("rock", slab((0.02, y + 0.05, -0.01), 0.16, 0.12, 0.1, variant + 77, sides))
    return m


# The frame each is placed in, written into its sidecar for whoever places it.
GATE = "x along the gateway (hinge post -x, latch post +x), the track on its -z side, the field +z; origin mid-gateway"
GRID = "x along the track, z across it (bars run along z); origin at the grid's middle, bars' tops 2 cm over y = 0"
FORD = "x along the track, z across it (the brook flows toward +z); origin mid-crossing; bed 0.16 m below y = 0 mid-ford"
SIGN = "the post at the origin; fingers point along +x, 135 and 250 degrees round from +x toward +z"
BARRIER = "x along the road, beside it (pivot post -x, rest post +x), arm swung open along the road; origin mid-arm"
CAIRN = "round; origin at the pile's middle"


def framed(frame, **levels):
    return {"frame": frame, **levels}


MODELS = [
    ("props", "field_gate_closed", "fieldGate-0", "Field gate, closed", lambda: field_gate(False),
     framed(GATE, mid=lambda: field_gate(False, 1), far=lambda: field_gate(False, 0))),
    ("props", "field_gate_open", "fieldGate-1", "Field gate, open", lambda: field_gate(True),
     framed(GATE, mid=lambda: field_gate(True, 1), far=lambda: field_gate(True, 0))),
    ("props", "cattle_grid", "cattleGrid-0", "Cattle grid", cattle_grid,
     framed(GRID, mid=lambda: cattle_grid(1), far=lambda: cattle_grid(0))),
    ("props", "ford", "ford-0", "Ford", ford, framed(FORD, mid=lambda: ford(1), far=lambda: ford(0))),
    ("props", "trail_signpost", "trailSign-0", "Trail signpost", trail_sign,
     framed(SIGN, mid=lambda: trail_sign(1), far=lambda: trail_sign(0))),
    ("props", "waymark_post", "trailSign-1", "Waymark post", waymark_post,
     framed("the post at the origin", mid=lambda: waymark_post(1), far=lambda: waymark_post(0))),
    ("props", "fire_barrier_open", "fireBarrier-0", "Fire-road barrier, open", fire_barrier,
     framed(BARRIER, mid=lambda: fire_barrier(1), far=lambda: fire_barrier(0))),
] + [("nature", f"cairn_{k}", f"cairn-{k}", f"Cairn {k + 1}", lambda k=k: cairn(k),
      framed(CAIRN, mid=lambda k=k: cairn(k, 1), far=lambda k=k: cairn(k, 0))) for k in range(3)]
