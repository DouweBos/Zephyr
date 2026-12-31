# What the crowds came in, for make_scenery.py: parked cars in a few colours, a camper van and a rail of bikes, which
# the renderer parks behind the fans at the finishes and summits (render's setpieces). Each runs along +x.
import math

from mathutils import Matrix

from scenery_kit import Model, Piece, cuboid, loft, tube, v3

CAR_COLOURS = ["signBlue", "carSilver", "red", "shutter"]


def prism(profile, z0, z1):
    """A side `profile` (x, y points, anticlockwise) extruded across z from `z0` to `z1`."""
    piece = Piece(dims=[max(p[0] for p in profile) - min(p[0] for p in profile), max(p[1] for p in profile) - min(p[1] for p in profile), z1 - z0])
    n = len(profile)
    near = [piece.vertex(v3(x, y, z1)) for x, y in profile]
    far = [piece.vertex(v3(x, y, z0)) for x, y in profile]
    for k in range(1, n - 1):
        piece.triangle(near[0], near[k], near[k + 1])
        piece.triangle(far[0], far[k + 1], far[k])
    for k in range(n):
        a, b = k, (k + 1) % n
        piece.triangle(near[a], far[a], far[b])
        piece.triangle(near[a], far[b], near[b])
    return piece


def wheels(m, xs, z, radius, width):
    for x in xs:
        for side in (-1, 1):
            c = side * z
            m.add("tyre", loft([v3(x, radius, c - width / 2), v3(x, radius, c + width / 2)], [radius, radius], 12, up=(0, 1, 0)))
            m.add("iron", loft([v3(x, radius, c + side * width / 2), v3(x, radius, c + side * (width / 2 + 0.01))], [radius * 0.6] * 2, 8, up=(0, 1, 0)))


def car(body):
    """A small hatchback, 4.1 m: body, glasshouse under a painted roof and pillars, lamps and wheels."""
    m = Model()
    half = 0.86
    m.add(body, prism([(-2.05, 0.3), (2.05, 0.3), (2.05, 0.72), (1.2, 0.9), (-2.0, 0.95), (-2.05, 0.8)], -half, half))
    m.add("glass", prism([(-1.85, 0.92), (1.05, 0.92), (0.35, 1.38), (-1.7, 1.38)], -half + 0.06, half - 0.06))
    m.add(body, prism([(-1.78, 1.38), (0.4, 1.38), (0.32, 1.45), (-1.72, 1.45)], -half + 0.04, half - 0.04))
    for x0, x1 in ((0.95, 0.3), (-0.55, -0.55), (-1.8, -1.68)):
        for side in (-1, 1):
            m.add(body, prism([(x0 - 0.05, 0.92), (x0 + 0.05, 0.92), (x1 + 0.05, 1.39), (x1 - 0.05, 1.39)], side * (half - 0.07) - 0.025, side * (half - 0.07) + 0.025))
    for side in (-1, 1):
        m.add("lamp", cuboid((2.04, 0.66, side * 0.6), (0.04, 0.1, 0.26)))
        m.add("red", cuboid((-2.04, 0.78, side * 0.62), (0.04, 0.12, 0.2)))
    m.add("iron", cuboid((2.0, 0.38, 0), (0.12, 0.16, 1.7)))
    m.add("iron", cuboid((-2.0, 0.38, 0), (0.12, 0.16, 1.7)))
    wheels(m, (1.32, -1.32), 0.74, 0.31, 0.2)
    return m


def camper():
    """A white camper van, 5.6 m: a tall box behind a sloped cab, a band of side windows and a stripe."""
    m = Model()
    half = 1.0
    m.add("paint", prism([(-2.8, 0.35), (2.8, 0.35), (2.8, 0.95), (2.3, 1.25), (1.7, 2.1), (1.7, 2.7), (-2.8, 2.7)], -half, half))
    m.add("glass", prism([(2.252, 1.318), (2.277, 1.335), (1.773, 2.049), (1.748, 2.032)], -half + 0.08, half - 0.08))
    for side in (-1, 1):
        z = side * (half + 0.005)
        m.add("glass", cuboid((1.95, 1.55, z), (0.6, 0.45, 0.01)))
        m.add("glass", cuboid((-0.6, 1.8, z), (1.6, 0.5, 0.01)))
        m.add("climbPaint", cuboid((-0.4, 1.12, z), (4.6, 0.12, 0.01)))
        m.add("lamp", cuboid((2.8, 0.75, side * 0.75), (0.04, 0.12, 0.25)))
        m.add("red", cuboid((-2.8, 0.9, side * 0.85), (0.04, 0.3, 0.12)))
    m.add("glass", cuboid((-2.805, 1.9, 0), (0.01, 0.5, 1.2)))
    m.add("iron", cuboid((-1.0, 2.75, 0), (1.0, 0.1, 0.9)))
    m.add("iron", cuboid((2.78, 0.42, 0), (0.14, 0.18, 1.96)))
    wheels(m, (1.9, -1.7), 0.86, 0.35, 0.22)
    return m


def bike(frame, x, lean, coarse=False):
    """One road bike along +x at `x`, leaning `lean` radians toward +z against the rail."""
    m = Model()
    r, base = 0.34, 0.5
    rear, front = v3(-base, r, 0), v3(base, r, 0)
    bb, seat, head = v3(-0.05, 0.3, 0), v3(-0.2, 0.86, 0), v3(0.38, 0.84, 0)
    steps = 7 if coarse else 14
    ring = [v3(math.cos(a) * r, r + math.sin(a) * r, 0) for a in (k / steps * 2 * math.pi for k in range(steps + 1))]
    for c in (rear, front):
        m.add("tyre", loft([v3(c.x + p.x, p.y, 0) for p in ring], [0.02] * (steps + 1), 3 if coarse else 4, up=(0, 0, 1)))
    for a, b in ((bb, seat), (seat, head), (head, bb), (rear, seat), (rear, bb)):
        m.add(frame, tube(a, b, 0.02 if coarse else 0.017, 3 if coarse else 5))
    if coarse:
        return turned(m, x, lean)
    m.add("iron", tube(head, front, 0.012, 4))
    m.add("iron", tube(head, head + v3(0.12, 0.1, 0), 0.012, 4))
    m.add("iron", tube(head + v3(0.12, 0.1, -0.2), head + v3(0.12, 0.1, 0.2), 0.012, 4))
    m.add("tyre", cuboid(seat + v3(0, 0.05, 0), (0.24, 0.04, 0.08)))
    return turned(m, x, lean)


def turned(m, x, lean):
    out = Model()
    c, s = math.cos(lean), math.sin(lean)
    for mat, pieces in m.parts.items():
        for p in pieces:
            out.add(mat, p, Matrix(((1, 0, 0, x), (0, c, -s, 0), (0, s, c, 0), (0, 0, 0, 1))))
    return out


def bike_rail(coarse=False):
    """Three bikes leant on a timber rail on two posts, 2.4 m along x, the rail to +z."""
    m = Model()
    for x in (-1.1, 1.1):
        m.add("timber", cuboid((x, 0.4, 0.3), (0.1, 1.0, 0.1)))
    m.add("timber", cuboid((0, 0.82, 0.3), (2.4, 0.08, 0.08)))
    for k, (frame, x) in enumerate((("climbPaint", -0.75), ("signBlue", 0.05), ("paint", 0.8))):
        m.merge(bike(frame, x, 0.26 + 0.04 * k, coarse))
    return m


MODELS = (
    [("props", f"parked_car_{k}", f"parked-{k}", f"Parked car {k + 1}", lambda c=c: car(c)) for k, c in enumerate(CAR_COLOURS)]
    + [("props", "camper_van", "parked-4", "Camper van", camper),
       ("props", "bike_rail", "parked-5", "Bikes on a rail", bike_rail, {"mid": bike_rail, "far": lambda: bike_rail(True)})]
)
