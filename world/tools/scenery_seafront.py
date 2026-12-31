# The seafront's dressing for make_scenery.py: palms for the harbour towns' quays, the beach's lifeguard tower,
# umbrellas and huts, and a harbour's ferris wheel. Bold, simple shapes in a few clean colours, ground at y = 0.
import math

from scenery_kit import Model, at, cuboid, facing, loft, tube, turn, v3


def palm(far=False):
    """A 7 m palm: a leaning, ringed trunk and a crown of drooping fronds, each a flat tapering blade."""
    m = Model()
    lean, height = 0.9, 7.2
    spine = [v3(lean * (t ** 1.6), height * t, 0) for t in (k / 6 for k in range(7))]
    m.add("thatch", loft([v3(0, -0.3, 0)] + spine[1:], [0.24, 0.22, 0.2, 0.19, 0.18, 0.17, 0.16], 5 if far else 8))
    if not far:
        for k in range(1, 6):
            p = spine[k]
            m.add("timber", loft([p + v3(0, -0.06, 0), p + v3(0, 0.06, 0)], [0.21 - k * 0.01] * 2, 8))
    top = spine[-1]
    fronds = 6 if far else 9
    for k in range(fronds):
        a = k / fronds * 2 * math.pi + 0.3
        out = v3(math.cos(a), 0, math.sin(a))
        reach, droop = 3.0 + 0.4 * (k % 2), 1.6 + 0.3 * (k % 3)
        n = 4 if far else 7
        path = [top + out * (reach * t) + v3(0, 0.7 * math.sin(t * math.pi) - droop * t * t, 0) for t in (i / (n - 1) for i in range(n))]
        widths = [(0.12 + 0.5 * math.sin(math.pi * min(1.0, t * 1.4)) * (1 - t * 0.5), 0.03) for t in (i / (n - 1) for i in range(n))]
        m.add("palmLeaf", loft(path, widths, 4))
    m.add("timber", loft([top + v3(0, -0.35, 0), top + v3(0, 0.15, 0)], [0.3, 0.1], 6))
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


def ferris_wheel(far=False):
    """A 26 m ferris wheel on two white A-frames: a white rim and spokes, gondolas in turn red, yellow and blue. Its
    wheel turns in the yz plane, seen face on along x."""
    m = Model()
    hub, radius = 15.0, 12.0
    sides = 16 if far else 32
    ring = [v3(0, hub + math.cos(k / sides * 2 * math.pi) * radius, math.sin(k / sides * 2 * math.pi) * radius) for k in range(sides + 1)]
    for x in (-0.9, 0.9):
        m.add("paint", loft([p + v3(x, 0, 0) for p in ring], [0.16] * len(ring), 4 if far else 5))
        for leg in (-1, 1):
            m.add("paint", tube((x * 2.6, -0.4, leg * 7.5), (x, hub, 0), 0.35, 4 if far else 6))
        spokes = 6 if far else 12
        for k in range(spokes):
            a = k / spokes * 2 * math.pi
            m.add("paint", tube((x, hub, 0), (x, hub + math.cos(a) * radius, math.sin(a) * radius), 0.06, 4))
    m.add("iron", tube((-1.4, hub, 0), (1.4, hub, 0), 0.55, 6 if far else 10))
    if far:
        return m
    colours = ["red", "paintYellow", "paintBlue"]
    for k in range(12):
        a = k / 12 * 2 * math.pi
        c = v3(0, hub + math.cos(a) * radius - 1.3, math.sin(a) * radius)
        m.add(colours[k % 3], cuboid(c, (1.5, 1.5, 1.7)))
        m.add("paint", cuboid(c + v3(0, 0.85, 0), (1.7, 0.18, 1.9)))
        m.add("glass", cuboid(c + v3(0, 0.15, 0), (1.55, 0.6, 1.2)))
    m.add("rock", cuboid((0, 0.2, 0), (9.0, 0.8, 18.0)))
    return m


MODELS = [
    ("props", "palm", "harbourProp-6", "Palm", palm, {"far": lambda: palm(True)}),
    ("props", "lifeguard_tower", "harbourProp-7", "Lifeguard tower", lifeguard_tower),
    ("props", "beach_umbrella", "harbourProp-8", "Beach umbrella", beach_umbrella, {"mid": beach_umbrella}),
    ("props", "beach_hut_blue", "harbourProp-9", "Beach hut, blue", lambda: beach_hut("paintBlue")),
    ("props", "beach_hut_yellow", "harbourProp-10", "Beach hut, yellow", lambda: beach_hut("paintYellow")),
    ("props", "ferris_wheel", "harbourProp-11", "Ferris wheel", ferris_wheel, {"far": lambda: ferris_wheel(True)}),
]
