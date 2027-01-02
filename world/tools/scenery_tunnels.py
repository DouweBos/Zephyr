# Road tunnels' pieces for make_scenery.py (spec/composites/tunnels.md): the portal in a rock face or an ashlar
# headwall, the lining in 1 m segments the world stretches along and across the bore, and the crown's lamps. Modelled
# for a 5 m clear half width (the world scales z to the road's own); x runs along the road into the hill, z to its
# right, y up from the road. After the Alpine and Norwegian road tunnels (a shotcrete collar in blasted rock, a painted
# pale band on the lower walls, LED lines) and the corniche and pass tunnels of about 1900 (ashlar, voussoirs, wings).
import math

from mathutils import Vector

import buildings_kit
from scenery_kit import Model, Piece, cuboid, facing, v3

# The renderer paints each by its name (render/src/shaders/tunnel.wgsl): panels and masonry courses from their uvs,
# rock, shotcrete and concrete in world space.
buildings_kit.MATERIALS.update({
    "shotcrete": ((0.40, 0.39, 0.36), 0.95), "tunnelPanel": ((0.80, 0.80, 0.77), 0.35),
    "ashlar": ((0.50, 0.49, 0.45), 0.9), "liningStone": ((0.50, 0.49, 0.45), 0.9), "voussoir": ((0.55, 0.53, 0.48), 0.85),
    "kerb": ((0.52, 0.52, 0.50), 0.9), "cutRock": ((0.30, 0.29, 0.27), 0.95), "sosSign": ((0.95, 0.95, 0.92), 0.4),
    "sosCabinet": ((0.80, 0.30, 0.08), 0.5),
})

HALF = 5.0
WALL_TOP = 3.5
CROWN = 6.5
LINING = 0.6
# The vault: a circle through the walls' tops and the crown.
ARC_Y = (HALF ** 2 + WALL_TOP ** 2 - CROWN ** 2) / (2 * (WALL_TOP - CROWN))
ARC_R = CROWN - ARC_Y
FLOOR = -0.6
WALKWAY = 1.0
PAINT_TOP = 3.0
# The portal's face stands this far out of where the bore begins (world PORTAL_SETBACK_M).
SETBACK = 3.0
# The bench the rock face steps back at over the collar (world FACE_BENCH_M), and its crown's height as modelled
# (place/tunnels.rs's CROWN_MODEL_M), which the world stretches up to the hill.
BENCH = 8.2
CROWN_MODEL = 2.8


def profile(grow=0.0, arc_steps=12, foot=-0.3):
    """The bore's outline from the left foot over the crown to the right foot, `grow` metres out: (z, y)."""
    h, r = HALF + grow, ARC_R + grow
    top = ARC_Y + math.sqrt(max(0.0, r * r - h * h))
    # From the right wall's top (angle `start`) over the crown at pi / 2 to the left's.
    start = math.atan2(top - ARC_Y, h)
    out = [(-h, foot), (-h, top)]
    for k in range(1, arc_steps):
        a = (math.pi - start) - (math.pi - 2 * start) * k / arc_steps
        out.append((r * math.cos(a), ARC_Y + r * math.sin(a)))
    return out + [(h, top), (h, foot)]


def inside(z, y, grow):
    """Whether (z, y) lies in the opening grown by `grow` (open below the road)."""
    if abs(z) >= HALF + grow:
        return False
    return y < WALL_TOP or z * z + (y - ARC_Y) ** 2 < (ARC_R + grow) ** 2


def snapped(z, y, grow, centre=(0.0, 1.5)):
    """A point inside the opening grown by `grow` moved out onto its edge, from the opening's middle."""
    if not inside(z, y, grow):
        return z, y, False
    cz, cy = centre
    lo, hi = 1.0, 40.0
    for _ in range(40):
        mid = (lo + hi) / 2
        if inside(cz + (z - cz) * mid, cy + (y - cy) * mid, grow):
            lo = mid
        else:
            hi = mid
    if abs(z - cz) < 1e-6 and abs(y - cy) < 1e-6:
        return z, y, True
    return cz + (z - cz) * hi, cy + (y - cy) * hi, True


def round_v(z, y, grow=0.0):
    """Metres up the wall from the road and on round the vault towards the crown, either side: the lining's v."""
    h, r = HALF + grow, ARC_R + grow
    top = ARC_Y + math.sqrt(max(0.0, r * r - h * h))
    if y <= top + 1e-6:
        return y
    start = math.atan2(top - ARC_Y, h)
    return top + r * (math.atan2(y - ARC_Y, abs(z)) - start)


def band(outline, x0, x1, outward, v=None, smooth=False):
    """An outline swept from x0 to x1: quads facing away from the bore's middle (`outward`) or into it. With `v` (one
    per point), its uvs: u from 0 to 1 along the segment, v as given (the lining's metres round from the road)."""
    p = Piece(smooth=smooth)
    for k, ((za, ya), (zb, yb)) in enumerate(zip(outline, outline[1:])):
        uv = (lambda u, i: (u, v[i])) if v else (lambda u, i: None)
        a, b = p.vertex(v3(x0, ya, za), uv(x0 + 0.5, k)), p.vertex(v3(x0, yb, zb), uv(x0 + 0.5, k + 1))
        c, d = p.vertex(v3(x1, yb, zb), uv(x1 + 0.5, k + 1)), p.vertex(v3(x1, ya, za), uv(x1 + 0.5, k))
        mid = Vector((0.0, (ya + yb) / 2 - 2.0, (za + zb) / 2))
        n = (p.points[b] - p.points[a]).cross(p.points[d] - p.points[a])
        if (n.dot(mid) > 0) == outward:
            p.triangle(a, b, c)
            p.triangle(a, c, d)
        else:
            p.triangle(a, c, b)
            p.triangle(a, d, c)
    return p


def ring_face(inner, outer, x, normal_x):
    """The flat ring between two outlines of the same count at x, facing along x."""
    p = Piece()
    for k in range(len(inner) - 1):
        q = [v3(x, inner[k][1], inner[k][0]), v3(x, inner[k + 1][1], inner[k + 1][0]),
             v3(x, outer[k + 1][1], outer[k + 1][0]), v3(x, outer[k][1], outer[k][0])]
        ids = [p.vertex(v) for v in q]
        n = (q[1] - q[0]).cross(q[3] - q[0])
        if n.x * normal_x > 0:
            p.triangle(ids[0], ids[1], ids[2])
            p.triangle(ids[0], ids[2], ids[3])
        else:
            p.triangle(ids[0], ids[2], ids[1])
            p.triangle(ids[0], ids[3], ids[2])
    return p


def split(outline, y):
    """The walls below `y`, each side, and the rest of the outline above it."""
    left = [(-HALF, outline[0][1]), (-HALF, y)]
    right = [(HALF, y), (HALF, outline[-1][1])]
    upper = [(-HALF, y)] + [(z, yy) for z, yy in outline if yy > y + 1e-6] + [(HALF, y)]
    return left, upper, right


def wall_parts(style):
    """A lining's lower walls' material: light panels (rock) or coursed stone (masonry)."""
    return "tunnelPanel" if style == 0 else "liningStone"


def niche_wall(part, outline, v, x0, x1, top, depth):
    """The right wall with a recess from x0 to x1, `top` high and `depth` deep: the wall either side and over it, and
    the recess's back, sides and head. Returns the pieces."""
    above = [(z, y) for z, y in outline if y > top + 1e-6]
    above = [(HALF, top)] + above if above and above[0][1] > above[-1][1] else above + [(HALF, top)]
    vs = [round_v(z, y) for z, y in above]
    out = [band(outline, -0.5, x0, False, v), band(outline, x1, 0.5, False, v), band(above, x0, x1, False, vs)]
    floor, back = 0.18, HALF + depth
    # The recess's faces carry the lining's uvs (u along, v up), so its courses and panels run on into it.
    def quad(points, normal):
        p = facing(points, normal)
        p.uvs = [(q.x + 0.5, q.y) for q in p.points]
        return p
    out.append(quad([v3(x0, floor, back), v3(x1, floor, back), v3(x1, top, back), v3(x0, top, back)], (0, 0, -1)))
    for x, n in ((x0, 1), (x1, -1)):
        out.append(quad([v3(x, floor, HALF), v3(x, floor, back), v3(x, top, back), v3(x, top, HALF)], (n, 0, 0)))
    out.append(quad([v3(x0, top, HALF), v3(x1, top, HALF), v3(x1, top, back), v3(x0, top, back)], (0, -1, 0)))
    out.append(quad([v3(x0, floor, HALF), v3(x1, floor, HALF), v3(x1, floor, back), v3(x0, floor, back)], (0, 1, 0)))
    return out


def lining(style, steps=12, detail=True, niche=False, rock_vault=False):
    """A metre of bore from x = -0.5 to 0.5: the walls and vault, the walkways, the slab under the road and the shell.
    `niche` cuts an emergency recess into the right wall (an SOS cabinet under a lit sign, or a masonry refuge);
    `rock_vault` leaves the vault over masonry walls as the blasted rock, unlined."""
    m = Model()
    inner = profile(0.0, steps)
    top = WALL_TOP if rock_vault else PAINT_TOP
    left, upper, right = split(inner, top)
    lower = wall_parts(style)
    vault = "shotcrete" if style == 0 else "liningStone"
    vof = lambda o: [round_v(z, y) for z, y in o]
    m.add(lower, band(left, -0.5, 0.5, False, vof(left)))
    if niche:
        for piece in niche_wall(lower, right, vof(right), -0.24, 0.24, 2.3, 0.7):
            m.add(lower, piece)
    else:
        m.add(lower, band(right, -0.5, 0.5, False, vof(right)))
    if rock_vault:
        # Blasted rock over the springing, overbroken unevenly: each ridge bulges and sinks along the segment (back to
        # its mean at both ends, so segments meet), so no ridge runs on as a straight plank.
        rough = profile(0.3, max(steps, 8) + 4, foot=top)[1:-1]
        xs = [-0.5 + t / 4 for t in range(5)] if detail else [-0.5, 0.5]

        def ridged(x):
            out = [(-HALF - 0.3, top)]
            for k, (z, y) in enumerate(rough):
                t = x + 0.5
                o = 0.16 * math.sin(k * 2.3 + 0.7) + 0.09 * math.sin(k * 5.1)
                o += (0.14 * math.sin(k * 3.7 + 1.3) * math.sin(math.pi * t) + 0.07 * math.sin(k * 1.9) * math.sin(2 * math.pi * t))
                d = math.hypot(z, y - ARC_Y) or 1.0
                out.append((z + z / d * o, y + (y - ARC_Y) / d * o))
            return out + [(HALF + 0.3, top)]
        p = Piece(smooth=True)
        rings = [[p.vertex(v3(x, y, z), (x + 0.5, round_v(z, y))) for z, y in ridged(x)] for x in xs]
        for a, b in zip(rings, rings[1:]):
            for k in range(len(a) - 1):
                p.triangle(a[k], b[k], b[k + 1])
                p.triangle(a[k], b[k + 1], a[k + 1])
        m.add("cutRock", p)
        for side in (-1, 1):
            m.add("liningStone", facing([v3(-0.5, top, side * HALF), v3(0.5, top, side * HALF),
                                         v3(0.5, top, side * (HALF + 0.3)), v3(-0.5, top, side * (HALF + 0.3))], (0, -1, 0)))
    else:
        m.add(vault, band(upper, -0.5, 0.5, False, vof(upper), smooth=True))
    # The shell: the hill's rock closing over the lining where the ground is thin or holed.
    m.add("rock", band(profile(LINING + 0.4, max(4, steps // 2), foot=FLOOR), -0.5, 0.5, True))
    m.add("shotcrete", cuboid((0, (FLOOR - 0.02) / 2, 0), (1.0, -FLOOR - 0.02, 2 * HALF)))
    if detail:
        for side in (-1, 1):
            m.add("kerb", cuboid((0, 0.08, side * (HALF - WALKWAY / 2)), (1.0, 0.2, WALKWAY)))
    if niche and style == 0:
        m.add("sosCabinet", cuboid((0, 1.2, HALF + 0.5), (0.3, 0.9, 0.36)))
        m.add("sosSign", cuboid((0, 2.62, HALF - 0.02), (0.36, 0.42, 0.04)))
    return m


def facets(cell, seed):
    """A blasted face's relief: flat facets, each its own tilt and depth, from the nearest of scattered sites."""
    rng = [(math.sin(seed + k * 12.9898) * 43758.5453) % 1.0 for k in range(4000)]
    sites = {}

    def site(i, j):
        if (i, j) not in sites:
            k = (i * 73 + j * 151) % 997
            sites[i, j] = (i + 0.2 + 0.6 * rng[k], j + 0.2 + 0.6 * rng[k + 1], (rng[k + 2] - 0.5) * 0.7,
                           (rng[k + 3] - 0.5) * 0.5, rng[k + 4] * 0.35)
        return sites[i, j]

    def depth(z, y):
        gz, gy = z / cell, y / cell
        best = None
        for i in range(math.floor(gz) - 1, math.floor(gz) + 2):
            for j in range(math.floor(gy) - 1, math.floor(gy) + 2):
                sz, sy, a, b, c = site(i, j)
                d = (gz - sz) ** 2 + (gy - sy) ** 2
                if best is None or d < best[0]:
                    best = (d, sz * cell, sy * cell, a, b, c)
        _, sz, sy, a, b, c = best
        return c + a * (z - sz) + b * (y - sy)
    return depth


def crown_top(z):
    """The crown's top over its bench as modelled (the world stretches it to the hill): ragged, lower to the sides."""
    return CROWN_MODEL + 0.3 * math.sin(z * 0.7) + 0.18 * math.sin(z * 1.9 + 1.0) - 0.012 * z * z


def face_x(z, y, relief):
    """How far back the face stands at (z, y): leaning into the hill, stepped back at its bench, broken in facets."""
    bench = 0.55 * min(1.0, max(0.0, (y - BENCH) / 0.35))
    return 0.3 + 0.09 * max(y, 0.0) + bench + relief(z, y)


def rock_face(cell=0.5, detail=True, crown=False):
    """The blasted face round a rock portal, 26 m wide, in flat facets leaning back into the hill: its lower face round
    the collar up to the bench, or its crown from the bench up (world FACE_BENCH_M), modelled CROWN_MODEL high for the
    world to stretch to the hill, closed back into the hill on top and at the sides."""
    m = Model()
    relief = facets(1.7, 3.1) if detail else (lambda z, y: 0.15)
    zs = [-13.0 + k * cell for k in range(int(26 / cell) + 1)]
    lo = (lambda z: BENCH) if crown else (lambda z: -1.5)
    hi = (lambda z: BENCH + crown_top(z)) if crown else (lambda z: BENCH)
    shift = BENCH if crown else 0.0
    rows = max(2, int((hi(0) - lo(0)) / cell))
    grid = {}
    p = Piece()
    for i, z in enumerate(zs):
        for j in range(rows + 1):
            y = lo(z) + (hi(z) - lo(z)) * j / rows
            zz, yy, snap = snapped(z, y, 0.35)
            x = max(face_x(zz, yy, relief), -0.2)
            grid[i, j] = (p.vertex(v3(0.3 if snap else x, yy - shift, zz)), snap)
    for i in range(len(zs) - 1):
        for j in range(rows):
            q = [grid[i, j], grid[i + 1, j], grid[i + 1, j + 1], grid[i, j + 1]]
            if all(s for _, s in q):
                continue
            a, b, c, d = (v for v, _ in q)
            p.triangle(a, c, b)
            p.triangle(a, d, c)
    m.add("rock", p)
    if crown:
        body = [(z, hi(z) - shift, face_x(z, hi(z), relief)) for z in zs]
        tp = Piece()
        for (za, ya, xa), (zb, yb, xb) in zip(body, body[1:]):
            ids = [tp.vertex(v3(xa, ya, za)), tp.vertex(v3(SETBACK + 0.5, ya, za)), tp.vertex(v3(SETBACK + 0.5, yb, zb)),
                   tp.vertex(v3(xb, yb, zb))]
            tp.triangle(ids[0], ids[2], ids[1])
            tp.triangle(ids[0], ids[3], ids[2])
        m.add("rock", tp)
    for z in (-13.0, 13.0):
        m.add("rock", facing([v3(0.3, lo(z) - shift, z), v3(SETBACK + 0.5, lo(z) - shift, z),
                              v3(SETBACK + 0.5, hi(z) - shift, z), v3(face_x(z, hi(z), relief), hi(z) - shift, z)],
                             (0, 0, 1 if z > 0 else -1)))
    return m


def wing_walls(part, height, drop, reach=7.0, thick=0.5, splay=1.2, steps=1):
    """Retaining walls down each side of the notch from the portal: `height` at the face, falling by `drop` to their
    ends `reach` metres out, splaying `splay` metres wider; in one sloping run, or stepped down in `steps`."""
    m = Model()
    for side in (-1, 1):
        root, tip = v3(0.2, 0, side * (HALF + 0.6)), v3(-reach, 0, side * (HALF + 0.6 + splay))
        along = tip - root
        n = Vector((along.z, 0, -along.x)).normalized() * -side
        for k in range(steps):
            t0, t1 = k / steps, (k + 1) / steps
            a, b = root + along * t0, root + along * t1
            h0 = height - drop * t0
            h1 = h0 if steps > 1 else height - drop
            for off, normal in ((0.0, n), (thick, -n)):
                o = -n * off
                m.add(part, facing([a + o + v3(0, -1.0, 0), b + o + v3(0, -1.0, 0), b + o + v3(0, h1, 0),
                                    a + o + v3(0, h0, 0)], normal))
            m.add(part, facing([a + v3(0, h0, 0), b + v3(0, h1, 0), b - n * thick + v3(0, h1, 0),
                                a - n * thick + v3(0, h0, 0)], (0, 1, 0)))
            if k + 1 < steps:
                h2 = height - drop * t1
                m.add(part, facing([b + v3(0, h2, 0), b + v3(0, h1, 0), b - n * thick + v3(0, h1, 0),
                                    b - n * thick + v3(0, h2, 0)], along))
        end = root + along
        h = height - drop * ((steps - 1) / steps if steps > 1 else 1.0)
        m.add(part, facing([end + v3(0, -1.0, 0), end - n * thick + v3(0, -1.0, 0), end - n * thick + v3(0, h, 0),
                            end + v3(0, h, 0)], along))
    return m


def collar(steps=12):
    """A rock portal's shotcrete collar: a 0.7 m ring round the opening standing 0.6 m proud, a drip lip over it."""
    m = Model()
    inner, outer = profile(0.0, steps, foot=-0.3), profile(0.7, steps, foot=-0.3)
    m.add("shotcrete", ring_face(inner, outer, -0.6, -1))
    m.add("shotcrete", band(inner, -0.6, SETBACK + 0.2, False))
    m.add("shotcrete", band(outer, -0.6, 0.4, True))
    lip_in, lip_out = profile(0.7, steps, foot=WALL_TOP), profile(0.95, steps, foot=WALL_TOP)
    m.add("shotcrete", ring_face(lip_in[1:-1], lip_out[1:-1], -0.75, -1))
    m.add("shotcrete", band(lip_out[1:-1], -0.75, -0.6, True))
    m.add("shotcrete", band(lip_in[1:-1], -0.75, -0.6, False))
    return m


def rock_portal(level=2):
    m = Model()
    m.merge(rock_face(0.5 if level == 2 else 1.5, level == 2))
    # The lower face's top, under where the crown stands (the crown sits on it, however the world stretches it).
    m.add("rock", facing([v3(face_x(z, BENCH, lambda a, b: 0.15), BENCH, z) for z in (-13.0, 13.0)]
                         + [v3(SETBACK + 0.5, BENCH, 13.0), v3(SETBACK + 0.5, BENCH, -13.0)], (0, 1, 0)))
    m.merge(collar(12 if level else 6))
    m.merge(wing_walls("kerb", 2.4, 1.7, reach=6.0))
    return m


def rock_crown(level=2):
    return rock_face(0.5 if level == 2 else 1.5, level == 2, crown=True)


def masonry_portal(level=2):
    """An ashlar headwall across the notch: voussoirs round the arch, a keystone, a string course, a parapet and
    splayed wing walls stepping down towards the road."""
    m = Model()
    steps = 12 if level else 6
    wall_half, wall_top, course = 10.5, 8.2, 7.9
    # The headwall: a grid of blocks with the arch cut out, the snapped edge behind the voussoirs.
    p = Piece()
    cell = 0.75 if level == 2 else 1.5
    zs = [-wall_half + k * cell for k in range(int(2 * wall_half / cell) + 1)]
    rows = 12
    grid = {}
    for i, z in enumerate(zs):
        for j in range(rows + 1):
            y = -1.5 + (course + 1.5) * j / rows
            zz, yy, snap = snapped(z, y, 0.5)
            grid[i, j] = (p.vertex(v3(0.0, yy, zz)), snap)
    for i in range(len(zs) - 1):
        for j in range(rows):
            q = [grid[i, j], grid[i + 1, j], grid[i + 1, j + 1], grid[i, j + 1]]
            if all(s for _, s in q):
                continue
            a, b, c, d = (v for v, _ in q)
            p.triangle(a, c, b)
            p.triangle(a, d, c)
    m.add("ashlar", p)
    # The body behind the face, into the hill.
    m.add("ashlar", cuboid((SETBACK / 2 + 0.25, (wall_top - 1.5) / 2, -wall_half - 0.4), (SETBACK + 0.5, wall_top + 1.5, 0.8)))
    m.add("ashlar", cuboid((SETBACK / 2 + 0.25, (wall_top - 1.5) / 2, wall_half + 0.4), (SETBACK + 0.5, wall_top + 1.5, 0.8)))
    # Its top reaches a metre past the mouth's hole in the ground, so nothing under it shows from above.
    m.add("ashlar", cuboid((SETBACK / 2 + 0.75, wall_top - 0.6, 0), (SETBACK + 1.5, 1.2, 2 * wall_half)))
    # The arch's reveal through the wall's depth, and the voussoirs: wedges standing 0.12 m proud, a keystone.
    inner = profile(0.0, steps, foot=-0.3)
    m.add("ashlar", band(inner, 0.0, SETBACK + 0.2, False))
    ring_in, ring_out = profile(0.0, steps, foot=WALL_TOP - 0.6), profile(0.85, steps, foot=WALL_TOP - 0.6)
    if level == 2:
        for k in range(1, len(ring_in) - 2):
            q_in, q_out = ring_in[k:k + 2], ring_out[k:k + 2]
            a = [v3(-0.12, q_in[0][1], q_in[0][0]), v3(-0.12, q_in[1][1], q_in[1][0])]
            b = [v3(-0.12, q_out[1][1], q_out[1][0]), v3(-0.12, q_out[0][1], q_out[0][0])]
            v = Piece()
            ids = [v.vertex(q, uv) for q, uv in zip([a[0], a[1], b[0], b[1]], [(k, 0), (k + 1, 0), (k + 1, 1), (k, 1)])]
            v.triangle(ids[0], ids[2], ids[1])
            v.triangle(ids[0], ids[3], ids[2])
            m.add("voussoir", v)
        m.add("ashlar", band(ring_out[1:-1], -0.12, 0.0, True))
    m.add("ashlar", cuboid((-0.18, CROWN + 0.45, 0), (0.36, 1.0, 0.7)))
    # Imposts at the springing, the string course and the parapet with its coping.
    for side in (-1, 1):
        m.add("ashlar", cuboid((-0.1, WALL_TOP - 0.2, side * (HALF + 0.45)), (0.2, 0.4, 0.9)))
    m.add("ashlar", cuboid((-0.12, course + 0.12, 0), (0.44, 0.24, 2 * wall_half + 0.4)))
    m.add("ashlar", cuboid((0.35, wall_top + 0.55, 0), (0.6, 1.1, 2 * wall_half)))
    m.add("shotcrete", cuboid((0.35, wall_top + 1.16, 0), (0.75, 0.12, 2 * wall_half + 0.1)))
    # Wing walls down the notch's sides, stepping down towards the road.
    m.merge(wing_walls("ashlar", 5.0, 3.0, reach=7.5, thick=0.7, splay=0.5, steps=3))
    return m


def lamp(style):
    """A crown lamp as it hangs on the vault: a slim LED bar (rock) or a round sodium lantern (masonry)."""
    m = Model()
    if style == 0:
        m.add("iron", cuboid((0, 0.05, 0), (1.2, 0.1, 0.24)))
        m.add("lamp", cuboid((0, -0.03, 0), (1.12, 0.07, 0.2)))
    else:
        m.add("iron", cuboid((0, 0.06, 0), (0.55, 0.14, 0.4)))
        m.add("iron", cuboid((0, 0.45, 0), (0.05, 0.7, 0.05)))
        m.add("lamp", cuboid((0, -0.06, 0), (0.48, 0.14, 0.34)))
    return m


def far_portal(style):
    m = Model()
    outline = profile(0.0, 4, foot=-0.3)
    m.add("rock" if style == 0 else "ashlar", ring_face(outline, profile(6.0, 4, foot=-0.3), 0.0, -1))
    m.add("shotcrete" if style == 0 else "ashlar", band(outline, 0.0, SETBACK, False))
    return m


MODELS = [
    ("props", "tunnel_portal_rock", "tunnelPortal-0", "Tunnel portal, rock", lambda: rock_portal(2),
     {"mid": lambda: rock_portal(1), "far": lambda: far_portal(0)}),
    ("props", "tunnel_crown_rock", "tunnelPortal-2", "Tunnel portal, rock crown", lambda: rock_crown(2),
     {"mid": lambda: rock_crown(1), "far": lambda: rock_face(6.5, False, crown=True)}),
    ("props", "tunnel_portal_masonry", "tunnelPortal-1", "Tunnel portal, masonry", lambda: masonry_portal(2),
     {"mid": lambda: masonry_portal(1), "far": lambda: far_portal(1)}),
    ("props", "tunnel_lining_rock", "tunnelLining-0", "Tunnel lining, rock", lambda: lining(0),
     {"mid": lambda: lining(0, 8, False), "far": lambda: lining(0, 4, False)}),
    ("props", "tunnel_lining_masonry", "tunnelLining-1", "Tunnel lining, masonry", lambda: lining(1),
     {"mid": lambda: lining(1, 8, False), "far": lambda: lining(1, 4, False)}),
    ("props", "tunnel_niche_sos", "tunnelLining-2", "Tunnel lining, rock, SOS niche", lambda: lining(0, niche=True),
     {"mid": lambda: lining(0, 8, False, niche=True), "far": lambda: lining(0, 4, False)}),
    ("props", "tunnel_niche_refuge", "tunnelLining-3", "Tunnel lining, masonry, refuge",
     lambda: lining(1, niche=True), {"mid": lambda: lining(1, 8, False, niche=True), "far": lambda: lining(1, 4, False)}),
    ("props", "tunnel_vault_bare", "tunnelLining-4", "Tunnel lining, masonry walls under bare rock",
     lambda: lining(1, rock_vault=True),
     {"mid": lambda: lining(1, 8, False, rock_vault=True), "far": lambda: lining(1, 4, False, rock_vault=True)}),
    ("props", "tunnel_lamp_led", "tunnelLamp-0", "Tunnel lamp, LED", lambda: lamp(0)),
    ("props", "tunnel_lamp_sodium", "tunnelLamp-1", "Tunnel lamp, sodium", lambda: lamp(1)),
]
