# Road tunnels' pieces for make_scenery.py (spec/composites/tunnels.md): the portal in a rock face or an ashlar
# headwall, the lining in 1 m segments the world stretches along and across the bore, and the crown's lamps. Modelled
# for a 5 m clear half width (the world scales z to the road's own); x runs along the road into the hill, z to its
# right, y up from the road. After the Alpine and Norwegian road tunnels (a shotcrete collar in blasted rock, a painted
# pale band on the lower walls, LED lines) and the corniche and pass tunnels of about 1900 (ashlar, voussoirs, wings).
import math

from mathutils import Vector

import buildings_kit
from scenery_kit import Model, Piece, cuboid, facing, lumps, v3

buildings_kit.MATERIALS.update({
    "shotcrete": ((0.40, 0.39, 0.36), 0.95), "tunnelPaint": ((0.74, 0.73, 0.69), 0.6),
    "ashlar": ((0.55, 0.50, 0.42), 0.9), "kerb": ((0.33, 0.33, 0.31), 0.9),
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
PAINT_TOP = 2.2
# The portal's face stands this far out of where the bore begins (world PORTAL_SETBACK_M).
SETBACK = 3.0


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


def band(outline, x0, x1, outward):
    """An outline swept from x0 to x1: quads facing away from the bore's middle (`outward`) or into it."""
    p = Piece()
    for (za, ya), (zb, yb) in zip(outline, outline[1:]):
        a, b = p.vertex(v3(x0, ya, za)), p.vertex(v3(x0, yb, zb))
        c, d = p.vertex(v3(x1, yb, zb)), p.vertex(v3(x1, ya, za))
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


def lining(style, steps=12, detail=True):
    """A metre of bore from x = -0.5 to 0.5: the walls and vault, the walkways, the slab under the road and the shell."""
    m = Model()
    inner = profile(0.0, steps)
    left, upper, right = split(inner, PAINT_TOP)
    lower = "tunnelPaint" if style == 0 else "ashlar"
    vault = "shotcrete" if style == 0 else "ashlar"
    for part in (left, right):
        m.add(lower, band(part, -0.5, 0.5, False))
    m.add(vault, band(upper, -0.5, 0.5, False))
    # The shell: the hill's rock closing over the lining where the ground is thin or holed.
    m.add("rock", band(profile(LINING + 0.4, max(4, steps // 2), foot=FLOOR), -0.5, 0.5, True))
    m.add("shotcrete", cuboid((0, (FLOOR - 0.02) / 2, 0), (1.0, -FLOOR - 0.02, 2 * HALF)))
    if detail:
        for side in (-1, 1):
            m.add("kerb", cuboid((0, 0.08, side * (HALF - WALKWAY / 2)), (1.0, 0.2, WALKWAY)))
    return m


def rock_face(cell=1.0, rough=0.45):
    """The blasted face round a rock portal: a lumpy wall 26 m wide, its opening at the collar's middle."""
    m = Model()
    grow, bump = 0.35, lumps(1.3, rough)
    zs = [-13.0 + k * cell for k in range(int(26 / cell) + 1)]
    top = lambda z: 9.6 - 0.018 * z * z + 0.35 * math.sin(z * 0.9) + 0.15 * math.sin(z * 2.3)
    rows = int(12.5 / cell)
    grid = {}
    p = Piece()
    for i, z in enumerate(zs):
        for j in range(rows + 1):
            y = -1.5 + (top(z) + 1.5) * j / rows
            zz, yy, snap = snapped(z, y, grow)
            u = Vector((zz * 0.13, yy * 0.17, 0.4)).normalized()
            x = -abs(bump(u)) * (0.2 if snap else 1.0) + 0.3
            grid[i, j] = (p.vertex(v3(x, yy, zz)), snap)
    for i in range(len(zs) - 1):
        for j in range(rows):
            q = [grid[i, j], grid[i + 1, j], grid[i + 1, j + 1], grid[i, j + 1]]
            if all(s for _, s in q):
                continue
            a, b, c, d = (v for v, _ in q)
            p.triangle(a, c, b)
            p.triangle(a, d, c)
    m.add("rock", p)
    # Its body back into the hill, closed on top and at the sides.
    body = [(z, top(z)) for z in zs]
    tp = Piece()
    for (za, ya), (zb, yb) in zip(body, body[1:]):
        ids = [tp.vertex(v3(0.3, ya, za)), tp.vertex(v3(SETBACK + 0.5, ya, za)), tp.vertex(v3(SETBACK + 0.5, yb, zb)),
               tp.vertex(v3(0.3, yb, zb))]
        tp.triangle(ids[0], ids[2], ids[1])
        tp.triangle(ids[0], ids[3], ids[2])
    m.add("rock", tp)
    for z in (-13.0, 13.0):
        m.add("rock", facing([v3(0.3, -1.5, z), v3(SETBACK + 0.5, -1.5, z), v3(SETBACK + 0.5, top(z), z),
                              v3(0.3, top(z), z)], (0, 0, 1 if z > 0 else -1)))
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
    m.merge(rock_face(1.0 if level == 2 else 2.0, 0.45 if level == 2 else 0.25))
    m.merge(collar(12 if level else 6))
    return m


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
    m.add("ashlar", cuboid((SETBACK / 2 + 0.25, wall_top - 0.6, 0), (SETBACK + 0.5, 1.2, 2 * wall_half)))
    # The arch's reveal through the wall's depth, and the voussoirs: wedges standing 0.12 m proud, a keystone.
    inner = profile(0.0, steps, foot=-0.3)
    m.add("ashlar", band(inner, 0.0, SETBACK + 0.2, False))
    ring_in, ring_out = profile(0.0, steps, foot=WALL_TOP - 0.6), profile(0.85, steps, foot=WALL_TOP - 0.6)
    if level == 2:
        for k in range(1, len(ring_in) - 2):
            q_in, q_out = ring_in[k:k + 2], ring_out[k:k + 2]
            a = [v3(-0.12, q_in[0][1], q_in[0][0]), v3(-0.12, q_in[1][1], q_in[1][0])]
            b = [v3(-0.12, q_out[1][1], q_out[1][0]), v3(-0.12, q_out[0][1], q_out[0][0])]
            m.add("ashlar", facing([a[0], a[1], b[0], b[1]], (-1, 0, 0)))
        m.add("ashlar", band(ring_out[1:-1], -0.12, 0.0, True))
    m.add("ashlar", cuboid((-0.18, CROWN + 0.45, 0), (0.36, 1.0, 0.7)))
    # Imposts at the springing, the string course and the parapet with its coping.
    for side in (-1, 1):
        m.add("ashlar", cuboid((-0.1, WALL_TOP - 0.2, side * (HALF + 0.45)), (0.2, 0.4, 0.9)))
    m.add("ashlar", cuboid((-0.12, course + 0.12, 0), (0.44, 0.24, 2 * wall_half + 0.4)))
    m.add("ashlar", cuboid((0.35, wall_top + 0.55, 0), (0.6, 1.1, 2 * wall_half)))
    m.add("shotcrete", cuboid((0.35, wall_top + 1.16, 0), (0.75, 0.12, 2 * wall_half + 0.1)))
    # Wing walls splaying out and down towards the road, holding the notch's banks.
    for side in (-1, 1):
        root, tip = v3(0.0, 0, side * wall_half), v3(-6.0, 0, side * (wall_half + 3.0))
        along = tip - root
        n = Vector((along.z, 0, -along.x)).normalized() * side
        for t0, t1 in ((0.0, 0.5), (0.5, 1.0)):
            a, b, h0, h1 = root + along * t0, root + along * t1, course - 5.0 * t0, course - 5.0 * t1
            for off, normal in ((0.0, -n), (0.8, n)):
                o = n * off
                m.add("ashlar", facing([a + o + v3(0, -1.5, 0), b + o + v3(0, -1.5, 0), b + o + v3(0, h1, 0),
                                        a + o + v3(0, h0, 0)], normal))
            m.add("ashlar", facing([a + v3(0, h0, 0), b + v3(0, h1, 0), b + n * 0.8 + v3(0, h1, 0),
                                    a + n * 0.8 + v3(0, h0, 0)], (0, 1, 0)))
        end = root + along
        m.add("ashlar", facing([end + v3(0, -1.5, 0), end + n * 0.8 + v3(0, -1.5, 0), end + n * 0.8 + v3(0, course - 5.0, 0),
                                end + v3(0, course - 5.0, 0)], along))
    return m


def lamp(style):
    """A crown lamp as it hangs on the vault: a slim LED bar (rock) or a round sodium lantern (masonry)."""
    m = Model()
    if style == 0:
        m.add("iron", cuboid((0, 0.05, 0), (1.2, 0.1, 0.24)))
        m.add("lamp", cuboid((0, -0.03, 0), (1.12, 0.07, 0.2)))
    else:
        m.add("iron", cuboid((0, 0.06, 0), (0.55, 0.14, 0.4)))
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
    ("props", "tunnel_portal_masonry", "tunnelPortal-1", "Tunnel portal, masonry", lambda: masonry_portal(2),
     {"mid": lambda: masonry_portal(1), "far": lambda: far_portal(1)}),
    ("props", "tunnel_lining_rock", "tunnelLining-0", "Tunnel lining, rock", lambda: lining(0),
     {"mid": lambda: lining(0, 8, False), "far": lambda: lining(0, 4, False)}),
    ("props", "tunnel_lining_masonry", "tunnelLining-1", "Tunnel lining, masonry", lambda: lining(1),
     {"mid": lambda: lining(1, 8, False), "far": lambda: lining(1, 4, False)}),
    ("props", "tunnel_lamp_led", "tunnelLamp-0", "Tunnel lamp, LED", lambda: lamp(0)),
    ("props", "tunnel_lamp_sodium", "tunnelLamp-1", "Tunnel lamp, sodium", lambda: lamp(1)),
]
