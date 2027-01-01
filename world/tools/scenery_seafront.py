# The seafront's dressing for make_scenery.py: palms for the harbour towns' quays, the beach's lifeguard tower,
# umbrellas and huts, a harbour's turning ferris wheel, and the promenade's railing and benches. Bold, simple shapes in
# a few clean colours, ground at y = 0.
import math

from mathutils import Vector

from scenery_kit import UP, Model, Piece, at, cuboid, facing, loft, tube, turn, v3


PALM_HEIGHT = 7.2


def _blade(m, mat, base, tip, half_width):
    """A leaflet: a flat, narrow blade from `base` to `tip`, widest near its base, both faces drawn (a fold would split
    every vertex at export)."""
    base, tip = Vector(base), Vector(tip)
    along = tip - base
    side = along.cross(UP)
    side = side.normalized() * half_width if side.length > 1e-4 else v3(half_width, 0, 0)
    mid = base + along * 0.42
    p = Piece(smooth=True, dims=[0.01, half_width * 2, along.length])
    uvs = ((0.5, 0.0), (1.0, 0.42), (0.5, 1.0), (0.0, 0.42))
    for back in (False, True):
        ids = [p.vertex(q, uv) for q, uv in zip((base, mid + side, tip, mid - side), uvs)]
        for a, b, c in ((0, 1, 2), (0, 2, 3)):
            p.triangle(ids[a], ids[c], ids[b]) if back else p.triangle(ids[a], ids[b], ids[c])
    m.add(mat, p)


def _frond(m, top, heading, rise, reach, droop, leaflets, width, mat="palmLeaf", folded=0.55, rachis=True):
    """A pinnate frond: a rachis arching out from the crown and leaflets either side, longest a third of the way out,
    hanging below it in a V so the frond reads as a drooping feather from any side."""
    out = v3(math.cos(heading), 0, math.sin(heading))
    side = out.cross(UP).normalized()
    n = leaflets + 1

    def along(t):
        return top + out * (reach * t) + UP * (rise * t - (abs(rise) * 0.55 + droop) * t * t)

    if rachis:
        m.add("palmStem", loft([along(i / 4) for i in range(5)], [0.05 - 0.01 * i for i in range(5)], 3))
    for i in range(1, n):
        t = i / n
        p = along(t)
        forward = (along(min(t + 0.05, 1.0)) - along(max(t - 0.05, 0.0))).normalized()
        length = width * (0.35 + 1.1 * math.sin(math.pi * min(1.0, 0.18 + t * 0.95)) * (1.0 - 0.45 * t))
        for s in (-1, 1):
            d = (side * s + forward * 0.55 - UP * folded).normalized()
            _blade(m, mat, p, p + d * length, 0.06 + 0.05 * (1 - t))


def palm(level="near", seed=3):
    """A 7 m coconut palm: a gently curved, tapering trunk of stacked leaf-scar rings, a fibrous boot under the crown,
    a crown of arching pinnate fronds (the upper ones rising, the lower ones hanging) and a few dead brown ones."""
    import random
    rng = random.Random(seed)
    m = Model()
    lean = 0.95
    far, mid = level == "far", level == "mid"
    rings = 6 if far else (8 if mid else 16)

    def spine(t):
        return v3(lean * t ** 1.7 + 0.12 * math.sin(t * math.pi), PALM_HEIGHT * t, 0.08 * math.sin(t * 2.2))

    path, radii = [v3(0, -0.3, 0)], [0.34]
    for k in range(rings + 1):
        t = k / rings
        r = 0.27 - 0.1 * t + (0.07 if t < 0.04 else 0.0)
        path.append(spine(t))
        radii.append(r)
        if not far and k < rings:
            # The scar between two rings: the trunk pinched, so its segments read in light.
            path.append(spine(t + 0.5 / rings))
            radii.append(r * 0.86)
    m.add("palmTrunk", loft(path, radii, 5 if far else 8))
    top = spine(1.0)
    m.add("palmDead", loft([top - UP * 1.0, top - UP * 0.4, top + UP * 0.15], [0.2, 0.33, 0.2], 6 if far else 8))
    live = 10 if far else (15 if mid else 20)
    leaflets = 5 if far else (8 if mid else 14)
    for k in range(live):
        heading = k * 2.39996 + rng.uniform(-0.2, 0.2)
        # Young fronds stand up out of the crown, old ones arch out and down.
        age = k / (live - 1)
        _frond(m, top + UP * 0.1, heading, rise=3.0 - 2.9 * age + rng.uniform(-0.25, 0.25), reach=2.6 + 1.3 * age + rng.uniform(-0.3, 0.3),
               droop=0.4 + 2.2 * age + rng.uniform(-0.2, 0.3), leaflets=leaflets, width=1.15 if not far else 1.4, rachis=not far)
    for k in range(0 if far else 3):
        heading = 0.9 + k * 2.1 + rng.uniform(-0.3, 0.3)
        _frond(m, top - UP * 0.35, heading, rise=-0.6, reach=1.0, droop=1.9, leaflets=7, width=0.65, mat="palmDead",
               folded=1.6, rachis=False)
    return m


def lifeguard_tower():
    """A lifeguard's hut on four splayed stilts, red walls and a white roof, a ramp down the back. Faces -z (the sea)."""
    m = Model()
    deck, w = 2.2, 2.0
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.add("paint", tube((sx * 1.25, -0.3, sz * 1.25), (sx * 0.85, deck, sz * 0.85), 0.09, 6))
    m.add("timber", cuboid((0, deck, 0), (w + 0.8, 0.14, w + 0.8)))
    m.add("red", cuboid((0, deck + 1.05, 0.15), (w, 2.0, w - 0.3)))
    m.add("glass", cuboid((0, deck + 1.35, -0.72), (w - 0.5, 0.8, 0.04)))
    m.add("paint", cuboid((0, deck + 2.15, 0.1), (w + 0.6, 0.2, w + 0.4)))
    m.add("paint", cuboid((0, deck + 0.55, -1.38), (w + 0.8, 0.08, 0.05)))
    for x in (-1.38, 1.38):
        m.add("paint", cuboid((x, deck + 0.55, 0), (0.05, 0.08, w + 0.8)))
    # A ladder up the back and a flag on a pole.
    for x in (-0.3, 0.3):
        m.add("timber", tube((x, -0.2, 2.1), (x, deck, 1.35), 0.05, 4))
    for k in range(1, 6):
        t = k / 6
        m.add("timber", tube((-0.3, deck * t, 2.1 - 0.75 * t), (0.3, deck * t, 2.1 - 0.75 * t), 0.035, 4))
    m.add("paint", tube((1.05, deck + 2.2, 0.9), (1.05, deck + 4.4, 0.9), 0.035, 5))
    m.add("red", cuboid((1.05, deck + 4.05, 1.35), (0.03, 0.5, 0.85)))
    return m


def beach_umbrella():
    """A beach umbrella: a white pole and a canopy of eight panels, red and white by turns."""
    m = Model()
    m.add("paint", tube((0, -0.3, 0), (0, 2.25, 0), 0.03, 5))
    rim, top, edge = 1.35, 2.35, 1.95
    for k in range(8):
        a, b = k / 8 * 2 * math.pi, (k + 1) / 8 * 2 * math.pi
        p, q = v3(math.cos(a) * rim, edge, math.sin(a) * rim), v3(math.cos(b) * rim, edge, math.sin(b) * rim)
        mat = "red" if k % 2 == 0 else "paint"
        apex = v3(0, top, 0)
        m.add(mat, facing([apex, p, q], (0, 1, 0)))
        m.add(mat, facing([apex, q, p], (0, -1, 0)))
    return m


def beach_hut(colour="paintBlue"):
    """A painted timber beach hut: walls in one bold colour, a white pitched roof and door frame. Door faces -z."""
    m = Model()
    w, d, h = 2.2, 2.4, 2.3
    m.add("timber", cuboid((0, 0.1, 0), (w + 0.3, 0.3, d + 0.3)))
    m.add(colour, cuboid((0, 0.25 + h / 2, 0), (w, h, d)))
    m.add("paint", cuboid((0, 0.25 + h * 0.42, -d / 2 - 0.02), (1.0, h * 0.84, 0.04)))
    m.add(colour, cuboid((0, 0.25 + h * 0.42, -d / 2 - 0.05), (0.8, h * 0.74, 0.04)))
    # The roof's two slopes, white, overhanging.
    ridge = 0.25 + h + 0.75
    for side in (-1, 1):
        mid = v3(side * (w / 4 + 0.08), (0.25 + h + ridge) / 2, 0)
        slope = math.atan2(0.75, w / 2 + 0.15)
        m.add("paint", cuboid((0, 0, 0), (w / 2 + 0.35, 0.08, d + 0.5)), at(turn(-side * slope, (0, 0, 1)), mid))
    gable = 0.25 + h
    for z in (-d / 2 - 0.01, d / 2 + 0.01):
        m.add(colour, facing([v3(-w / 2, gable, z), v3(w / 2, gable, z), v3(0, ridge - 0.05, z)], (0, 0, -1 if z < 0 else 1)))
    return m


# The wheel's hub height and radius, and its gondolas; the renderer turns the wheel and hangs the gondolas from its
# rim at the same numbers (render `dressing::modelled`).
HUB, RADIUS, GONDOLAS = 15.0, 12.0, 12


def ferris_wheel(far=False):
    """A 26 m ferris wheel's stand: two white A-frames on a stone plinth holding the axle. Its wheel (`ferris_rotor`)
    turns in the yz plane, seen face on along x, the gondolas hanging from its rim."""
    m = Model()
    for x in (-0.9, 0.9):
        for leg in (-1, 1):
            m.add("paint", tube((x * 2.6, -0.4, leg * 7.5), (x * 1.3, HUB, 0), 0.35, 4 if far else 6))
        if not far:
            m.add("paint", tube((x * 2.1, 4.0, -5.6), (x * 2.1, 4.0, 5.6), 0.12, 5))
    m.add("iron", tube((-1.9, HUB, 0), (1.9, HUB, 0), 0.55, 6 if far else 10))
    m.add("rock", cuboid((0, 0.2, 0), (9.0, 0.8, 18.0)))
    if not far:
        # A ticket booth at the foot, in the wheel's red.
        m.add("red", cuboid((0, 1.6, -10.5), (2.4, 2.0, 1.8)))
        m.add("paint", cuboid((0, 2.75, -10.5), (2.8, 0.2, 2.2)))
    return m


def ferris_rotor(far=False):
    """The wheel: two white rims joined by cross ties, twelve spokes each side and the hub, origin on the hub; it turns
    about x."""
    m = Model()
    sides = 16 if far else 40
    ring = [v3(0, math.cos(k / sides * 2 * math.pi) * RADIUS, math.sin(k / sides * 2 * math.pi) * RADIUS) for k in range(sides + 1)]
    for x in (-0.9, 0.9):
        m.add("paint", loft([p + v3(x, 0, 0) for p in ring], [0.16] * len(ring), 4 if far else 6))
        spokes = 6 if far else GONDOLAS
        for k in range(spokes):
            a = (k + 0.5) / spokes * 2 * math.pi
            m.add("paint", tube((x, 0, 0), (x, math.cos(a) * RADIUS, math.sin(a) * RADIUS), 0.06, 4))
    if not far:
        for k in range(GONDOLAS):
            a = k / GONDOLAS * 2 * math.pi
            p = (math.cos(a) * RADIUS, math.sin(a) * RADIUS)
            m.add("paint", tube((-0.95, p[0], p[1]), (0.95, p[0], p[1]), 0.07, 5))
            # A light at each tie, so the rim reads as a lit ring at dusk.
            m.add("lamp", cuboid((0, p[0] * 1.02, p[1] * 1.02), (0.3, 0.3, 0.3)))
    m.add("iron", tube((-1.2, 0, 0), (1.2, 0, 0), 0.8, 8 if far else 12))
    m.add("paint", tube((-1.25, 0, 0), (1.25, 0, 0), 0.35, 8))
    return m


def ferris_gondola(colour):
    """One gondola, hung from its pivot on the rim (the file's origin): a hanger, a rounded cabin with windows, a roof."""
    m = Model()
    m.add("iron", tube((0, 0.0, 0), (0, -0.6, 0), 0.05, 5))
    m.add("paint", tube((-0.95, 0, 0), (0.95, 0, 0), 0.05, 5))
    m.add(colour, cuboid((0, -1.45, 0), (1.5, 1.2, 1.7)))
    m.add("glass", cuboid((0, -1.25, 0), (1.55, 0.55, 1.4)))
    m.add("glass", cuboid((0, -1.25, 0), (1.2, 0.55, 1.75)))
    m.add("paint", cuboid((0, -0.75, 0), (1.75, 0.16, 1.95)))
    m.add(colour, loft([v3(0, -0.68, 0), v3(0, -0.45, 0)], [0.9, 0.2], 8))
    m.add("paint", cuboid((0, -2.08, 0), (1.6, 0.1, 1.8)))
    return m


def promenade_railing():
    """3 m of the promenade's sea railing along x, facing -z (the sea): white cast posts with ball finials every 1.5 m,
    a rounded top rail, a mid rail and a row of slim balusters."""
    m = Model()
    for x in (-1.5, 0.0):
        m.add("paint", cuboid((x, 0.5, 0), (0.09, 1.2, 0.09)))
        m.add("paint", cuboid((x, 0.03, 0), (0.18, 0.12, 0.18)))
        m.add("paint", loft([v3(x, 1.08, 0), v3(x, 1.2, 0)], [0.07, 0.03], 6))
    m.add("paint", loft([v3(-1.5, 1.02, 0), v3(1.5, 1.02, 0)], [0.045, 0.045], 6))
    m.add("paint", cuboid((0, 0.55, 0), (3.0, 0.04, 0.04)))
    m.add("paint", cuboid((0, 0.12, 0), (3.0, 0.04, 0.04)))
    for k in range(12):
        x = -1.375 + k * 0.25
        if abs(x) > 0.06 and abs(x + 1.5) > 0.06:
            m.add("paint", cuboid((x, 0.57, 0), (0.025, 0.9, 0.025)))
    return m


def bench():
    """A seafront bench facing -z: green cast-iron ends, timber slats for seat and back, 1.8 m long."""
    m = Model()
    for x in (-0.8, 0.8):
        m.add("bench", cuboid((x, 0.22, -0.18), (0.06, 0.44, 0.06)))
        m.add("bench", cuboid((x, 0.4, 0.14), (0.06, 0.8, 0.06)))
        m.add("bench", cuboid((x, 0.43, -0.02), (0.06, 0.05, 0.42)))
        m.add("bench", cuboid((x, 0.62, -0.14), (0.05, 0.05, 0.3)))
    for k in range(4):
        m.add("timber", cuboid((0, 0.46, -0.19 + k * 0.1), (1.8, 0.035, 0.08)))
    for k in range(3):
        m.add("timber", cuboid((0, 0.56 + k * 0.13, 0.16 + k * 0.02), (1.8, 0.09, 0.03)), at(turn(-0.18, (1, 0, 0)), (0, 0, 0)))
    return m


MODELS = [
    ("props", "palm", "harbourProp-6", "Palm", palm, {"mid": lambda: palm("mid"), "far": lambda: palm("far")}),
    ("props", "lifeguard_tower", "harbourProp-7", "Lifeguard tower", lifeguard_tower),
    ("props", "beach_umbrella", "harbourProp-8", "Beach umbrella", beach_umbrella, {"mid": beach_umbrella}),
    ("props", "beach_hut_blue", "harbourProp-9", "Beach hut, blue", lambda: beach_hut("paintBlue")),
    ("props", "beach_hut_yellow", "harbourProp-10", "Beach hut, yellow", lambda: beach_hut("paintYellow")),
    ("props", "ferris_wheel", "harbourProp-11", "Ferris wheel", ferris_wheel, {"far": lambda: ferris_wheel(True)}),
    ("props", "ferris_rotor", "ferris-0", "Ferris wheel's wheel", ferris_rotor, {"far": lambda: ferris_rotor(True), "pivot": "hub"}),
    ("props", "ferris_gondola_red", "ferris-1", "Ferris wheel gondola, red", lambda: ferris_gondola("red"), {"pivot": "rim"}),
    ("props", "ferris_gondola_yellow", "ferris-2", "Ferris wheel gondola, yellow", lambda: ferris_gondola("paintYellow"), {"pivot": "rim"}),
    ("props", "ferris_gondola_blue", "ferris-3", "Ferris wheel gondola, blue", lambda: ferris_gondola("paintBlue"), {"pivot": "rim"}),
    ("props", "promenade_railing", "harbourProp-12", "Promenade railing", promenade_railing),
    ("props", "bench", "harbourProp-13", "Seafront bench", bench, {"mid": bench}),
]
