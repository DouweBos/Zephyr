# Heuvelland's castle ruin and marl cave for make_buildings.py (South Limburg: Valkenburg's ruin on its spur, the
# mergelgrotten's quarry faces). Both face +x (the ruin's gate, the cave's mouth) and reach well below ground, the
# ruin on a battered footing for its hill, the cave's face and back tucked into the slope it stands against.
import math
import random

from mathutils import Matrix, Vector

from buildings_kit import MATERIALS, Model
from buildings_parts import arch_outline, facade_frame
from heuvelland_kit import arch_ring, facade, merged

MATERIALS.update({"foliage": ((0.01, 0.024, 0.005), 0.9)})

FOOTING = -4.0


def along_frame(a, b):
    """A wall's frame from a to b (x, z on the ground): local z along it, local x across it (to its right), y up."""
    d = Vector((b[0] - a[0], 0, b[1] - a[1]))
    length = d.length
    d.normalize()
    right = Vector((d.z, 0, -d.x))
    frame = Matrix.Identity(4)
    for row in range(3):
        frame[row][0], frame[row][1], frame[row][2], frame[row][3] = right[row], (0, 1, 0)[row], d[row], (a[0], 0, a[1])[row]
    return frame, length


def ragged(length, height, rng, level, fallen=False):
    """A broken wall's outline (along, up), counter-clockwise from its foot: its top a jagged random walk, slanting
    and breaking off in steps, drawn from one profile at every level (lighter levels keep every second or third point)
    so the silhouette holds as it changes level."""
    xs, hs = [0.0], []
    while xs[-1] < length - 0.3:
        xs.append(min(length, xs[-1] + rng.uniform(0.5, 1.5)))
    xs[-1] = length
    lo, hi = (0.15, 0.4) if fallen else (0.45, 1.0)
    h = height * rng.uniform(0.75, 1.0) * (0.5 if fallen else 1.0)
    low_end = rng.choice((0, 1))
    top = []
    for k, x in enumerate(xs):
        h = min(hi, max(lo, h / height + rng.uniform(-0.16, 0.16))) * height
        # Walls break down toward one end.
        fade = 1.0 - 0.35 * (x / length if low_end else 1 - x / length)
        y = h * fade
        if k and not fallen and rng.random() < 0.22:
            # A clean break: the wall steps down (or up) where a block came away.
            top.append((x, top[-1][1]))
        top.append((x, y))
    keep = {"near": 1, "mid": 2}.get(level, 4)
    top = [p for k, p in enumerate(top) if k % keep == 0 or k == len(top) - 1]
    pts = [(0.0, 0.6), (length, 0.6)] + list(reversed(top))
    out = [pts[0]]
    for p in pts[1:]:
        if abs(p[0] - out[-1][0]) > 1e-6 or abs(p[1] - out[-1][1]) > 1e-6:
            out.append(p)
    return out, top


def wall(m, a, b, thick, height, level, fallen=False, arches=(), tufts=True, patch=False):
    """A curtain wall's stretch from a to b: a battered stone footing down the hill, the marl wall on it broken off
    raggedly (or fallen to a stump among its rubble), round arches through it, turf along its top, a brick repair."""
    rng = random.Random(int(a[0] * 131 + a[1] * 17 + b[0] * 7 + b[1] * 3) & 0xFFFF)
    frame, length = along_frame(a, b)
    with m.at(frame):
        # The footing: wider at the foot, in harder grey stone, reaching down the spur.
        m.prism([(-thick / 2 - 0.9, FOOTING), (thick / 2 + 0.9, FOOTING), (thick / 2 + 0.05, 1.0), (-thick / 2 - 0.05, 1.0)],
                -0.4, length + 0.4, "rock")
        outline, top = ragged(length, height, rng, level, fallen)
        with m.at(Matrix.Rotation(-math.pi / 2, 4, "Y")):
            # Local x is now along the wall, local z across it (extruded through the thickness).
            body = lambda mm: mm.prism(outline, -thick / 2, thick / 2, "marl")
            if arches:
                with m.solid():
                    body(m)
                for along, bottom, wide, tall in arches:
                    o = arch_outline(along, bottom, wide, tall, {"near": 8, "mid": 4}.get(level, 3))
                    m.carve(lambda c, o=o: c.prism(o, -thick / 2 - 0.2, thick / 2 + 0.2, "marl"))
                    if level != "far":
                        for side in (-1, 1):
                            with m.at(Matrix.Translation((0, 0, side * thick / 2)) @ (Matrix.Identity(4) if side > 0 else Matrix.Rotation(math.pi, 4, "Y"))):
                                arch_ring(m, facade((0, 0, 0), (0, 0, 1), (1, 0, 0)), along * side, bottom, wide, tall, "mid",
                                          mat="rock", ring=0.32, proud=0.05)
            else:
                body(m)
            if fallen:
                rubble(m, length, thick, rng, level)
            if level == "far":
                return length
            for (x0, y0), (x1, y1) in zip(top, top[1:]):
                if tufts and x1 - x0 > 0.2 and rng.random() < 0.5:
                    # Turf along the broken top, following its slant.
                    turn = math.atan2(y1 - y0, x1 - x0)
                    m.box(((x0 + x1) / 2, (y0 + y1) / 2 + 0.08, 0), (math.hypot(x1 - x0, y1 - y0) + 0.05, 0.2, thick + 0.12), "leaves",
                          rot=Matrix.Rotation(turn, 3, "Z"))
            if patch and length > 5:
                x = length * rng.uniform(0.3, 0.6)
                h = min(y for _, y in top) * 0.6
                m.box((x, h / 2 + 0.8, thick / 2 + 0.01), (1.8, h * 0.6, 0.04), "brick", skip=("-z",))
    return length


def rubble(m, length, thick, rng, level):
    """Where the wall came down: a low heap along its foot each side, and fallen blocks strewn over it."""
    for side in (-1, 1):
        heap = [(0.3, -0.3), (length - 0.3, -0.3), (length - 0.6, 0.5), (length * 0.6, 1.0), (length * 0.3, 0.8), (0.7, 0.4)]
        z0, z1 = (thick / 2 - 0.1, thick / 2 + 1.7) if side > 0 else (-thick / 2 - 1.7, -thick / 2 + 0.1)
        m.prism(heap, z0, z1, "marl")
    if level == "far":
        return
    blocks = int(length / (0.7 if level == "near" else 1.6))
    for _ in range(blocks):
        size = rng.uniform(0.45, 1.1)
        x = rng.uniform(0.5, length - 0.5)
        z = rng.choice((-1, 1)) * (thick / 2 + rng.uniform(0.3, 2.2))
        rot = Matrix.Rotation(rng.uniform(0, 3), 3, "Y") @ Matrix.Rotation(rng.uniform(-0.4, 0.4), 3, "X")
        on_heap = abs(z) - thick / 2 < 1.5
        y = 0.75 + size * 0.2 if on_heap else size * 0.3
        m.box((x, y, z), (size * 1.3, size * 0.7, size), rng.choice(("marl", "marl", "rock")), rot=rot)


def keep(m, centre, size, height, thick, level):
    """The keep: a square tower open to the sky, its four walls broken off at different heights, round-arched windows
    high up, a breach through its foot facing the court."""
    cx, cz = centre
    h = size / 2
    corners = [(cx + h, cz - h), (cx + h, cz + h), (cx - h, cz + h), (cx - h, cz - h)]
    for k in range(4):
        a, b = corners[k], corners[(k + 1) % 4]
        # Each wall runs a thickness past the next corner, so the corners close.
        frame, length = along_frame(a, b)
        d = Vector((b[0] - a[0], b[1] - a[1])).normalized()
        a2 = (a[0] - d.x * thick / 2, a[1] - d.y * thick / 2)
        b2 = (b[0] + d.x * thick / 2, b[1] + d.y * thick / 2)
        arches = [(length / 2 + thick / 2, height * 0.5, 1.1, 2.0)]
        if k == 0:
            arches.append((length / 2 + thick / 2, 0.6, 2.2, 3.4))
        part = Model()
        part.materials = m.materials
        wall(part, a2, b2, thick, height * (1.0 if k in (1, 2) else 0.82), level, arches=arches, patch=k == 3)
        merged(m, part)


def castle_ruin(level):
    """A castle ruin on its spur, as Valkenburg's: a ring of broken marl curtain walls on a battered grey footing
    following the hill, a fallen stretch and its rubble, a gate arch at +x, the roofless keep at the west end, a hall's
    arcade standing alone in the court; turf along the broken tops, brick repairs."""
    m = Model()
    ring = [(19.0, -3.0), (15.5, -12.5), (4.0, -17.5), (-9.0, -16.0), (-17.5, -8.0), (-18.5, 5.0), (-10.0, 15.5),
            (3.0, 17.5), (14.0, 12.0)]
    heights = [6.5, 7.5, 2.0, 6.0, 8.0, 7.0, 5.5, 2.4, 6.5]
    fallen = {2, 7}
    for k in range(len(ring)):
        a, b = ring[k], ring[(k + 1) % len(ring)]
        thick = 2.0
        if k == len(ring) - 1:
            # The gate: the last stretch, back to the first point, pierced by a round arch facing the road.
            part = Model()
            part.materials = m.materials
            _, length = along_frame(a, b)
            wall(part, a, b, thick, 8.0, level, arches=[(length * 0.55, 0.0, 3.6, 5.2)])
            merged(m, part)
            continue
        wall(m, a, b, thick, heights[k], level, fallen=k in fallen, patch=k in (1, 5))
    keep(m, (-11.5, 2.0), 9.0, 14.0, 2.2, level)
    # The hall's arcade: one long wall standing in the court, three arches through it.
    part = Model()
    part.materials = m.materials
    wall(part, (-2.0, -7.5), (11.0, -5.0), 1.4, 8.5, level, arches=[(2.6, 0.4, 2.4, 4.6), (6.6, 0.4, 2.4, 4.6), (10.6, 0.4, 2.4, 4.6)])
    merged(m, part)
    # A cross wall's stump between the arcade and the curtain.
    wall(m, (11.0, -5.0), (15.0, -11.0), 1.4, 3.2, level, fallen=True)
    return m


def marl_cave(level):
    """A marl quarry face with a cave mouth, as the mergelgrotten open at a road's side: a cream-yellow face of
    vertical facets with bedding ledges and dark flint bands, curving back into the hill at its ends, turf over its
    top; a round-arched portal of marl blocks, the dark gallery behind, an iron grille with one leaf open."""
    m = Model()
    rng = random.Random(11)
    half, top, back, foot = 7.0, 7.0, -3.4, -2.2
    # The face's line in plan, z from +half to -half: facets jittered, bending back into the hill at both ends.
    # One profile for every level (lighter ones keep every other point), so the face holds its shape.
    n = 18
    line = []
    for k in range(n + 1):
        z = half - 2 * half * k / n
        bend = max(0.0, abs(z) - half * 0.75) / (half * 0.25)
        x = 0.35 + rng.uniform(-0.35, 0.35) - 3.2 * bend * bend
        if abs(z) < 2.6:
            x = 0.35  # flat where the portal is set in
        line.append((x, z))
    if level == "far":
        line = line[::2]
    plan = [(back, half)] + line + [(back, -half)]
    with m.solid():
        with m.at(Matrix.Rotation(-math.pi / 2, 4, "X")):
            # Local z is up: the plan's (x, z) lies in local (x, -y).
            outline = [(x, -z) for x, z in plan]
            if area(outline) < 0:
                outline.reverse()
            m.prism(outline, foot, top, "marl")
    face = facade((0.35, 0, 0), (1, 0, 0), (0, 0, -1))
    gate = arch_outline(0, 0, 3.6, 4.2, 10 if level == "near" else 5)
    with m.at(facade_frame(face)):
        m.carve(lambda c: c.prism(gate, -5.0, 0.2, "oak"))
        m.face([(x, y, -4.9) for x, y in gate], "oak")
    arch_ring(m, face, 0, 0, 3.6, 4.2, level, mat="marl", ring=0.6, proud=0.22, keystone="rock", segments=9)
    with m.at(facade_frame(face)):
        for s in (-1, 1):
            m.box((s * 2.1, 1.2, 0.11), (0.6, 2.4, 0.22), "marl", skip=("-z",))
        grille(m, level)
    if level != "far":
        # Bedding ledges and flint bands following the face's facets, broken round the portal.
        for y, mat, proud, tall in ((1.3, "marl", 0.12, 0.16), (2.5, "iron", 0.04, 0.07), (3.8, "marl", 0.12, 0.16),
                                    (5.0, "iron", 0.04, 0.07), (6.1, "marl", 0.14, 0.18), (-0.3, "rock", 0.03, 1.0)):
            # The damp grey foot runs the whole face; the rest stops where the face turns into the hill.
            spans = ((2.75, 6.6), (-6.6, -2.75)) if y < 0 else ((2.8, 5.2), (-5.2, -2.8)) if y < 5.2 else ((-5.2, 5.2),)
            for z0, z1 in spans:
                run = clip(line, z0, z1)
                strip = [(x - 0.2, -z) for x, z in run] + [(x + proud, -z) for x, z in reversed(run)]
                if area(strip) < 0:
                    strip.reverse()
                with m.at(Matrix.Rotation(-math.pi / 2, 4, "X")):
                    m.prism(strip, y, y + tall, mat)
    knoll(m, line, half, top, level)
    if level != "far":
        # Scrub along the face's top edge, some of it hanging over.
        for k in range(6):
            z0 = -5.5 + k * 2.2 + rng.uniform(-0.6, 0.6)
            # A clump: two or three bushes of bramble and hazel, dark and light, one leaning over the edge.
            for _ in range(rng.choice((2, 3))):
                r = rng.uniform(0.45, 0.95)
                c = (rng.uniform(-1.4, 0.1), top + 0.1, z0 + rng.uniform(-0.8, 0.8))
                rings = 4 if level == "near" else 2
                m.loft([(0, r * math.sin(math.pi * j / rings) * rng.uniform(0.85, 1.15),
                         (c[0], c[1] + r * 0.7 * (1 - math.cos(math.pi * j / rings)), c[2])) for j in range(rings + 1)],
                       7 if level == "near" else 5, rng.choice(("leaves", "foliage")), phase=rng.uniform(0, 1))
    return m


def knoll(m, line, half, top, level):
    """The hill the face is cut into: turf over the top from a lip at the face's edge, falling away to the ground
    behind and to both sides, where a low marl skirt carries the face round into the flanks."""
    wide, deep, ground = half + 4.5, -10.0, -0.4
    cols = 24 if level == "near" else 12

    def front(z):
        if abs(z) <= half:
            run = clip(line, z - 1e-3, z + 1e-3)
            return (run[0][0] if run else line[0][0]) + 0.1
        return line[0][0] - (abs(z) - half) * 0.5

    def lip(z):
        t = max(0.0, abs(z) - (half - 0.6)) / (wide - half + 0.6)
        return ground + (top + 0.2 - ground) * 0.5 * (1 + math.cos(math.pi * min(1.0, t)))

    # Rows back from the face: level over the cut face's slab (to x = -4.3), then down to the ground.
    plateau = -4.3
    backs = [-1.4, plateau, -6.2, -8.1, deep] if level == "near" else [plateau, -7.2, deep]
    grid = []
    for i in range(len(backs) + 1):
        row = []
        for j in range(cols + 1):
            z = wide - 2 * wide * j / cols
            x = front(z) if i == 0 else min(backs[i - 1], front(z) - 0.3)
            u = min(1.0, max(0.0, (plateau - x) / (plateau - deep)))
            fall = 1 - (3 * u * u - 2 * u * u * u)
            hump = 0.3 * math.sin(math.pi * min(1.0, (front(z) - x) / (front(z) - deep))) if abs(z) < half else 0.0
            row.append(Vector((x, ground + (lip(z) - ground) * fall + hump, z)))
        grid.append(row)
    rows = len(grid) - 1
    for i in range(rows):
        for j in range(cols):
            a, b, c, d = grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]
            m.face([a, b, c, d], "leaves")
    # The skirt under the turf's front edge beside the face, down into the ground.
    for j in range(cols):
        a, b = grid[0][j], grid[0][j + 1]
        if abs(a.z) <= half - 0.5 and abs(b.z) <= half - 0.5:
            continue
        m.face([a, Vector((a.x, ground - 0.6, a.z)), Vector((b.x, ground - 0.6, b.z)), b], "marl")


def clip(line, z0, z1):
    """The face's plan line (x, z) between z0 and z1, its ends found on the line."""
    def at(z):
        for (xa, za), (xb, zb) in zip(line, line[1:]):
            if min(za, zb) <= z <= max(za, zb) and za != zb:
                t = (z - za) / (zb - za)
                return (xa + (xb - xa) * t, z)
        return None
    inside = [p for p in line if z0 < p[1] < z1]
    ends = [at(z1)] + inside + [at(z0)]
    return [p for p in ends if p is not None]


def grille(m, level):
    """The mouth's iron grille: the left leaf shut in the arch, the right swung out toward the road."""
    r, spring = 1.8, 4.2 - 1.8
    bars = 6 if level != "far" else 3
    for side, turn in ((-1, 0.0), (1, math.radians(70))):
        hinge = Matrix.Translation((side * r, 0, -0.25)) @ Matrix.Rotation(side * turn, 4, "Y")
        with m.at(hinge):
            for k in range(bars + 1):
                u = (k + 0.5) / (bars + 1) * r
                x = -side * u
                top = spring + math.sqrt(max(0.0, r * r - (side * r + x) ** 2)) - 0.1
                if level == "far":
                    continue
                m.box((x, (0.05 + top) / 2, 0), (0.035, top - 0.05, 0.035), "iron")
            if level != "far":
                for y in (0.35, 1.5, spring - 0.1):
                    m.box((-side * r / 2, y, 0), (r - 0.05, 0.05, 0.04), "iron")


def area(pts):
    return sum(pts[k][0] * pts[(k + 1) % len(pts)][1] - pts[(k + 1) % len(pts)][0] * pts[k][1] for k in range(len(pts))) / 2


RUINS = [
    ("buildings", "castle_ruin", "castleRuin-0", "Castle ruin", castle_ruin),
    ("buildings", "marl_cave", "marlCave-0", "Marl cave", marl_cave),
]
