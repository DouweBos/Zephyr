# Landmarks for make_scenery.py: the beacon tower, the fort, the col refuge, the market hall, the arches over sprints
# and summits, the fishing boat, the yacht and the windmill's sails. Fronts face -z unless noted.
import math

from scenery_houses import add_roof_x, door, plain_roof, tiled_roof, window
from scenery_kit import Facade, Model, at, beam, cuboid, ellipsoid, facing, loft, tube, turn, v3


def battlements(m, center, sx, sz, y):
    """A row of merlons round a rectangle's top, `sx` by `sz`."""
    for along_x in (True, False):
        along, across = (sx, sz) if along_x else (sz, sx)
        count = int(along / 1.6)
        for k in range(count):
            t = (k + 0.5) / count * along - along / 2
            for side in (-1, 1):
                p = v3(t, y, side * across / 2) if along_x else v3(side * across / 2, y, t)
                m.add("rock", cuboid(v3(*center) + p, (0.8, 0.9, 0.8)))


def beacon():
    m = Model()
    m.add("rock", loft([v3(0, -2, 0), v3(0, 1, 0), v3(0, 12.4, 0)], [3.6, 3.3, 2.8], 18))
    m.add("rock", loft([v3(0, 12.4, 0), v3(0, 13.2, 0)], [3.2, 3.2], 18))
    for k in range(10):
        a = k / 10 * 2 * math.pi
        m.add("rock", cuboid((math.cos(a) * 2.9, 13.7, math.sin(a) * 2.9), (0.9, 1.0, 0.9)))
    # The brazier on its iron post.
    m.add("iron", tube((0, 13.2, 0), (0, 15.5, 0), 0.14, 8))
    m.add("iron", loft([v3(0, 15.3, 0), v3(0, 16.3, 0)], [0.3, 0.9], 12))
    for y in (3.5, 7.5):
        a = y * 0.7
        m.add("glass", cuboid((math.cos(a) * 3.05, y, math.sin(a) * 3.05), (0.35, 1.3, 0.35)))
    door(m, Facade((0, 0, -3.25), (0, 0, -1), (-1, 0, 0)), 0)
    return m


def fort():
    m = Model()
    half, height = 18.0, 7.0
    walls = [((0, 0, -half), (half * 2, 3)), ((0, 0, half), (half * 2, 3)), ((-half, 0, 0), (3, half * 2)), ((half, 0, 0), (3, half * 2))]
    for c, (sx, sz) in walls:
        c = v3(*c)
        m.add("rock", cuboid(c + v3(0, height / 2 - 2, 0), (sx, height + 4, sz)))
        m.add("rock", cuboid(c + v3(0, -1.5, 0), (sx + 1.2, 3, sz + 1.2)))
    battlements(m, (0, height + 0.45, 0), half * 2 + 3, half * 2 + 3, 0)
    for cx in (-1, 1):
        for cz in (-1, 1):
            c = v3(cx * half, 0, cz * half)
            m.add("rock", loft([c + v3(0, -3, 0), c + v3(0, height + 2.5, 0)], [5.0, 4.4], 16))
            for k in range(9):
                a = k / 9 * 2 * math.pi
                m.add("rock", cuboid(c + v3(math.cos(a) * 4.1, height + 3, math.sin(a) * 4.1), (0.9, 1.0, 0.9)))
            m.add("roof", loft([c + v3(0, height + 2.5, 0), c + v3(0, height + 6.5, 0)], [3.6, 0.1], 16))
    # The gatehouse in the front wall, its arch dark, a flagpole over it.
    m.add("rock", cuboid((0, height / 2 + 0.5, -half), (8, height + 3, 5)))
    battlements(m, (0, height + 4.45, -half), 8, 5, 0)
    m.add("iron", cuboid((0, 2.2, -half - 2.52), (3.2, 4.4, 0.1)))
    m.add("iron", tube((0, height + 4, -half), (0, height + 12, -half), 0.08, 6))
    m.add("red", cuboid((1.1, height + 11, -half), (2.2, 1.3, 0.05)))
    # The keep in the court.
    m.add("rock", cuboid((4, 4, 4), (12, 12, 10)))
    m.merge(tiled_roof((4, 10, 4), 12, 10, 3.5))
    return m


def fort_far():
    """The fort far off: its curtain walls, towers under their cones, the gatehouse and the keep."""
    m = Model()
    half, height = 18.0, 7.0
    for c, (sx, sz) in (((0, 0, -half), (half * 2, 3)), ((0, 0, half), (half * 2, 3)), ((-half, 0, 0), (3, half * 2)), ((half, 0, 0), (3, half * 2))):
        m.add("rock", cuboid(v3(*c) + v3(0, height / 2 - 1, 0), (sx, height + 2, sz)))
    for cx in (-1, 1):
        for cz in (-1, 1):
            c = v3(cx * half, 0, cz * half)
            m.add("rock", loft([c + v3(0, -1, 0), c + v3(0, height + 3.5, 0)], [5.0, 4.4], 8))
            m.add("roof", loft([c + v3(0, height + 3.5, 0), c + v3(0, height + 6.5, 0)], [3.6, 0.1], 8))
    m.add("rock", cuboid((0, height / 2 + 1, -half), (8, height + 2, 5)))
    m.add("rock", cuboid((4, 4, 4), (12, 12, 10)))
    m.merge(plain_roof((4, 10, 4), 12, 10, 3.5))
    return m


def refuge():
    m = Model()
    m.add("rock", cuboid((0, 1.1, 0), (10, 4.2, 7)))
    add_roof_x(m, (0, 3.2, 0), 7, 10, 3.4)
    for end in (-1, 1):
        x = end * 5.0
        m.add("timber", facing([v3(x, 3.2, -3.5), v3(x, 3.2, 3.5), v3(x, 6.5, 0)], (end, 0, 0)))
    front = Facade((0, 0, -3.5), (0, 0, -1), (-1, 0, 0))
    door(m, front, 1.5)
    for along in (-2.5, 3.8):
        window(m, front, along, 1.6, 0.8, 0.9, shutters=True)
    m.add("rock", cuboid((-3, 5.6, 1.4), (0.8, 3, 0.8)))
    m.add("timber", cuboid((-1, 0.45, -4.1), (2.4, 0.1, 0.45)))
    return m


def market_hall():
    m = Model()
    length, width = 18.0, 9.0
    m.add("rock", cuboid((0, -0.5, 0), (length + 0.6, 1.4, width + 0.6)))
    for i in range(7):
        for z in (-width / 2 + 0.4, width / 2 - 0.4):
            nudge = 0.4 if i == 0 else -0.4 if i == 6 else 0
            m.add("rock", cuboid((i * 3 - 9 + nudge, 1.9, z), (0.6, 3.8, 0.6)))
    for x in (-length / 2 + 0.4, length / 2 - 0.4):
        m.add("rock", cuboid((x, 1.9, 0), (0.6, 3.8, 0.6)))
    for z in (-width / 2 + 0.4, width / 2 - 0.4):
        m.add("wall", cuboid((0, 4, z), (length, 0.5, 0.5)))
    for x in (-length / 2 + 0.4, length / 2 - 0.4):
        m.add("wall", cuboid((x, 4, 0), (0.5, 0.5, width)))
    add_roof_x(m, (0, 4.3, 0), width, length, 3.8)
    # Stalls under it: tables with red awnings.
    for x in (-6, -1.5, 3, 7):
        m.add("timber", cuboid((x, 0.85, -2), (2.2, 0.12, 1.0)))
        m.add("red", cuboid((x, 2.4, -2.3), (2.4, 0.06, 1.4)))
    return m


def sprint_banner(span, far=False):
    """A sprint's bold arch over a `span` half-width road: one thick rounded green tube from verge to verge, white bands
    at its feet and shoulders, and a chequered board under its crown each face. Along x (the way it's ridden)."""
    m = Model()
    post, height, bend, r = span + 1.4, 6.6, 1.8, 0.5
    path = [v3(0, -0.3, -post), v3(0, height - bend, -post)]
    for k in range(1, 8):
        a = k / 8 * math.pi / 2
        path.append(v3(0, height - bend + math.sin(a) * bend, -post + bend - math.cos(a) * bend))
    path += [v3(0, height, -post + bend), v3(0, height, post - bend)]
    for k in range(1, 8):
        a = k / 8 * math.pi / 2
        path.append(v3(0, height - bend + math.cos(a) * bend, post - bend + math.sin(a) * bend))
    path += [v3(0, height - bend, post), v3(0, -0.3, post)]
    sides = 6 if far else 14
    m.add("sprintPaint", loft(path[::2] + [path[-1]] if far else path, [(r, r * 0.8)] * len(path), sides))
    for side in (-1, 1):
        z = side * post
        m.add("rock", cuboid((0, -0.05, z), (1.5, 0.4, 1.5)))
        if far:
            continue
        for y in (0.9, 1.4, height - bend - 0.3):
            m.add("paint", loft([v3(0, y, z), v3(0, y + 0.22, z)], [r + 0.03, r + 0.03], 14))
    # The chequered board hangs under the crown, a white ground with two rows of dark squares.
    bw, bh, mid = post * 2 - 2 * bend, 1.0, v3(0, height - r - 0.55, 0)
    m.add("paint", cuboid(mid, (0.12, bh, bw)))
    if far:
        return m
    cells = int(bw / 0.5)
    for face in (-1, 1):
        for row in range(2):
            for c in range(cells):
                if (c + row) % 2 == 0:
                    z = (c + 0.5) * bw / cells - bw / 2
                    m.add("iron", cuboid(mid + v3(face * 0.07, (row - 0.5) * 0.5, z), (0.02, 0.5, bw / cells)))
    return m


def lattice(m, a, b, width):
    """A square lattice mast from `a` to `b`: four chords and a rung each metre."""
    a, b = v3(*a), v3(*b)
    along = (b - a).normalized()
    side = v3(1, 0, 0) if abs(along.y) > 0.9 else v3(0, 1, 0)
    other = along.cross(side)
    h = width / 2
    corners = [side * h + other * h, side * h - other * h, -side * h - other * h, -side * h + other * h]
    for c in corners:
        m.add("iron", tube(a + c, b + c, 0.05, 6))
    for k in range(int((b - a).length) + 1):
        p = a + along * k
        for i in range(4):
            m.add("iron", tube(p + corners[i], p + corners[(i + 1) % 4], 0.03, 4))


def disc(c, radius, face, sides=6):
    ring = [c + v3(0, math.cos(k * 2 * math.pi / sides) * radius, math.sin(k * 2 * math.pi / sides) * radius) for k in range(sides)]
    return facing(ring, (face, 0, 0))


def polka_dots(m, centre, height, width, pitch, radius, keep_clear):
    rows, columns = int(height / pitch), int(width / pitch)
    face = -1 if centre.x < 0 else 1
    for r in range(rows):
        for c in range(columns):
            y = (r + 0.5) * pitch - rows * pitch / 2
            z = (c + (0.5 if r % 2 == 0 else 1.0)) * pitch - columns * pitch / 2
            if abs(z) < width / 2 - radius and (keep_clear == 0 or math.hypot(y, z) > keep_clear):
                m.add("climbPaint", disc(centre + v3(0, y, z), radius, face))


def peak(base, width, height):
    """A flat white mountain on the roundel, standing off it toward ±x."""
    n = (1 if base.x > 0 else -1, 0, 0)
    a, b = base + v3(0, -height / 2, -width / 2), base + v3(0, -height / 2, width / 2)
    c, d, e = base + v3(0, height / 2, width * 0.08), base + v3(0, height * 0.05, -width * 0.28), base + v3(0, height * 0.12, width * 0.42)
    m = Model()
    for tri in ((a, b, c), (a, c, d), (b, e, c)):
        m.add("paint", facing(list(tri), n))
    return m


def climb_arch(span):
    """A summit's arch: lattice towers in polka-dot wraps, a gantry with the climber's banner and a red roundel each face.
    Along x (the way it's ridden)."""
    m = Model()
    post, height, leg = span + 1.2, 8.0, 0.9
    for side in (-1, 1):
        z = side * post
        m.add("rock", cuboid((0, -0.1, z), (1.2, 0.5, 1.2)))
        lattice(m, (0, 0, z), (0, height, z), leg)
        for face in (-1, 1):
            x = face * (leg / 2 + 0.04)
            m.add("paint", cuboid((x, 3.6, z), (0.04, 4.8, leg + 0.1)))
            # Clear of the wrap's face (at x ± 0.02): coplanar dots z-fought and flickered.
            polka_dots(m, v3(x + face * 0.045, 3.6, z), 4.8, leg + 0.1, 0.42, 0.12, 0)
    lattice(m, (0, height - 0.5, -post), (0, height - 0.5, post), 1.0)
    bh, bw = 2.3, post * 2 - leg - 0.2
    mid = v3(0, height - 2.25, 0)
    m.add("paint", cuboid(mid, (0.08, bh, bw)))
    for dy in (-bh / 2, bh / 2):
        m.add("climbPaint", cuboid(mid + v3(0, dy, 0), (0.1, 0.16, bw)))
    for face in (-1, 1):
        x = face * 0.05
        polka_dots(m, mid + v3(face * 0.065, 0, 0), bh - 0.4, bw, 0.6, 0.15, 1.25)
        m.add("climbPaint", loft([mid + v3(x, 0, 0), mid + v3(x * 1.3, 0, 0)], [0.95, 0.95], 24))
        m.merge(peak(mid + v3(x * 1.5, -0.1, 0), 1.1, 0.8))
    return m


def fishing_boat():
    """A red hull half under the water, a white wheelhouse, a mast and boom."""
    m = Model()
    m.add("red", ellipsoid((0, -0.1, 0), (4.4, 1.2, 1.6), 8, 16))
    m.add("wall", cuboid((0.2, 0.95, 0), (7.4, 0.18, 2.6)))
    m.add("wall", cuboid((1, 1.95, 0), (1.9, 1.9, 1.7)))
    m.add("red", cuboid((1, 2.95, 0), (2.1, 0.12, 1.9)))
    for z in (-0.86, 0.86):
        m.add("glass", cuboid((1, 2.3, z), (1.4, 0.55, 0.04)))
    m.add("glass", cuboid((1.96, 2.3, 0), (0.04, 0.55, 1.3)))
    m.add("iron", tube((-1.2, 1, 0), (-1.2, 7, 0), 0.07, 6))
    m.add("iron", tube((-1.2, 2.4, 0), (-3.9, 1.8, 0), 0.05, 6))
    return m


def sailboat():
    """A 9 m yacht under sail: white hull, mast and two sails, bow toward -z."""
    m = Model()
    m.add("paint", loft([v3(0, 0.3, 4.2), v3(0, 0.35, 1.5), v3(0, 0.4, -2.5), v3(0, 0.6, -4.5)],
                        [(0.9, 0.35), (1.4, 0.45), (1.3, 0.45), (0.1, 0.25)], 8))
    m.add("iron", tube((0, 0.5, -0.6), (0, 12, -0.6), 0.07, 5))
    m.add("paint", cuboid((0, 6.6, 1.3), (0.03, 9.6, 3.6)), turn(-0.17, (1, 0, 0)))
    m.add("paint", cuboid((0, 5.6, -2.4), (0.03, 8.5, 2.6)), turn(0.2, (1, 0, 0)))
    return m


def windmill_sails():
    """The smock mill's four latticed sails round the hub (the file's origin), two clothed; facing -z. The world turns
    them about z."""
    m = Model()
    for k in range(4):
        angle = k * math.pi / 2 + math.pi / 4
        along, across = v3(math.cos(angle), math.sin(angle), 0), v3(-math.sin(angle), math.cos(angle), 0)
        face = v3(0, 0, -0.45)
        m.add("timber", beam(face, face + along * 13.5, 0.32))
        start, length, width = face + along * 2.2, 11.1, 2.4
        for offset in (0.25, width):
            m.add("wall", beam(start + across * offset, start + across * offset + along * length, 0.11))
        m.add("wall", beam(start - across * 0.25, start - across * 0.25 + along * length, 0.08))
        for bar in range(21):
            p = start + along * (bar / 20 * length)
            m.add("wall", beam(p - across * 0.5, p + across * width, 0.07))
        if k % 2 == 0:
            centre = start + along * (length * 0.52) + across * (width / 2 + 0.1) + v3(0, 0, -0.08)
            spin = turn(math.atan2(along.y, along.x) - math.pi / 2, (0, 0, 1))
            m.add("paint", cuboid((0, 0, 0), (width - 0.2, length * 0.9, 0.04)), at(spin, centre))
    return m


MODELS = [
    ("buildings", "beacon", "beacon-0", "Beacon tower", beacon),
    ("buildings", "fort", "fort-0", "Fort", fort, {"far": fort_far}),
    ("buildings", "refuge", "refuge-0", "Col refuge", refuge),
    ("buildings", "market_hall", "marketHall-0", "Market hall", market_hall),
    ("props", "sprint_banner_road", "sprintBanner-0", "Sprint arch over a road", lambda: sprint_banner(4.6),
     {"far": lambda: sprint_banner(4.6, True)}),
    ("props", "sprint_banner_lane", "sprintBanner-1", "Sprint arch over a lane", lambda: sprint_banner(3.0),
     {"far": lambda: sprint_banner(3.0, True)}),
    ("props", "climb_arch_road", "climbBanner-0", "Summit arch over a road", lambda: climb_arch(4.6)),
    ("props", "climb_arch_lane", "climbBanner-1", "Summit arch over a lane", lambda: climb_arch(3.0)),
    ("props", "fishing_boat", "boat-0", "Fishing boat", fishing_boat, {"afloat": True}),
    ("props", "sailboat", "sailboat-0", "Yacht under sail", sailboat, {"afloat": True}),
    ("props", "windmill_sails", "sails-0", "Windmill sails", windmill_sails, {"pivot": "hub"}),
]
