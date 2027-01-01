# Heuvelland's carree farmstead for make_buildings.py: a closed South-Limburg courtyard farm about 30 m square, four
# wings round a cobbled yard, entered through the round-arched gate (poort) of the marl gatehouse wing at +x. The
# vakwerk farmhouse closes the north (+z), the stables the south, the big barn the back (-x); each wing's roof runs on
# into its neighbours' slopes, so the ridges step as the real ones do. Plinths reach 1.5 m down for the slope.
import math

from mathutils import Matrix

from buildings_kit import Model
from buildings_parts import arch_outline, chimney, facade_frame, gabled_block
from heuvelland_kit import arch_ring, dark_roof, door, facade, merged, plinth, quad, quoins, surround, vakwerk, window

PITCH = math.radians(50)
FOOT = -1.5
HALF = 15.0
YARD_X = (-6.0, 8.0)      # the yard between the barn's and the gatehouse's yard faces
YARD_Z = (-8.5, 8.0)      # and between the stables' and the farmhouse's
GATE_W, GATE_H = 4.0, 4.6


def wing(m, centre, turn):
    """A wing's own frame: its ridge along local z, its local +x turned by `turn` about y."""
    return m.at(Matrix.Translation(centre) @ Matrix.Rotation(turn, 4, "Y"))


def faces(w, l):
    """A block's facades in its own frame: +x, -x, +z, -z."""
    return (facade((w / 2, 0, 0), (1, 0, 0), (0, 0, -1)), facade((-w / 2, 0, 0), (-1, 0, 0), (0, 0, 1)),
            facade((0, 0, l / 2), (0, 0, 1), (1, 0, 0)), facade((0, 0, -l / 2), (0, 0, -1), (-1, 0, 0)))


def part(face, centre_along, normal_shift=0.0):
    """The stretch of a facade centred `centre_along` along it: a facade of its own there."""
    return facade(face.point(centre_along, 0, normal_shift), face.normal, face.right)


def gatehouse(m, level):
    """The front wing: marl on a blue-stone plinth, brick quoins, the arched gate through it with its brick ring and
    marl keystone, a date stone, the oak leaves standing half open; small windows out, the living rooms' onto the yard."""
    w, l, eave = 7.0, 2 * HALF, 6.0
    rise = w / 2 * math.tan(PITCH)
    with wing(m, (HALF - w / 2, 0, 0), 0.0):
        gabled_block(m, w, l, eave, rise - 0.14, "marl")
        out, yard, north, south = faces(w, l)
        with m.at(facade_frame(out)):
            m.carve(lambda c: c.prism(arch_outline(0, 0, GATE_W, GATE_H, 10), -w - 0.3, 0.1, "marl"))
        for face in (out, yard):
            arch_ring(m, face, 0, 0, GATE_W, GATE_H, level, ring=0.5, keystone="marl", segments=8)
        with m.at(facade_frame(out)):
            m.box((0, 5.55, 0.04), (1.0, 0.5, 0.1), "rock", skip=("-z",))
        gate_leaves(m, w, level)
        for along in (-11.0, -5.6, 5.6, 11.0):
            surround(m, out, along, 4.4, 0.7, 0.9, flat(level))
            window(m, out, along, 4.4, 0.7, 0.9, level, reveal="marl", panes=(2, 2), sill="rock")
        for along in (-9.5, 9.5):
            surround(m, out, along, 1.9, 0.55, 0.65, flat(level))
            window(m, out, along, 1.9, 0.55, 0.65, level, reveal="marl", panes=(1, 2))
        # The yard face shows between the side wings: the gatehouse's rooms look in on the yard.
        for along in (-6.6, 6.4):
            surround(m, yard, along, 4.4, 0.8, 1.0, flat(level))
            window(m, yard, along, 4.4, 0.8, 1.0, level, reveal="marl", sill="rock")
        for along in (-6.6, 6.4):
            surround(m, yard, along, 1.9, 0.8, 1.05, flat(level))
            window(m, yard, along, 1.9, 0.8, 1.05, level, reveal="marl", sill="rock", shutters=True)
        door(m, yard, 4.0, 0.5, 1.0, 2.1, level, frame="brick")
        surround(m, yard, 4.0, 1.55, 1.0, 2.1, flat(level))
        for end in (north, south):
            for along, y, size in ((1.4, 1.9, (0.7, 0.9)), (0.0, eave + rise * 0.3, (0.6, 0.7))):
                surround(m, end, along, y, *size, flat(level))
                window(m, end, along, y, *size, level, reveal="marl", panes=(2, 2))
        for sz in (-1, 1):
            quoins(m, w / 2, sz * l / 2, 1, sz, 0.5, eave, level, course=0.55)
        plinth(m, w, l, 0.5, foot=FOOT, gaps={"+x": [(-GATE_W / 2, GATE_W / 2)], "-x": [(-GATE_W / 2, GATE_W / 2)]})
        dark_roof(m, (0, eave, 0), w, l, rise, flat(level))
        chimney(m, 0.0, 6.0, eave + rise * 0.5, eave + rise + 0.8, level, "brick")


def gate_leaves(m, w, level):
    """The gate's two oak leaves, hung inside the arch at the street face and standing some 35 degrees open."""
    r = GATE_W / 2
    spring = GATE_H - r
    steps = 5 if level == "near" else 2
    for s in (-1, 1):
        # Leaf outline from its hinge (u = 0) to where the two meet (u = r), following the arch, a hand short of it.
        top = [(r * k / steps, spring + math.sqrt(max(0.0, r * r - (r - r * k / steps) ** 2)) - 0.12) for k in range(steps + 1)]
        outline = [(0.0, 0.05), (r - 0.04, 0.05)] + [(u if u < r else r - 0.04, y) for u, y in reversed(top)]
        # Its u runs from the hinge toward the gate's middle, swung 35 degrees in from closed.
        a, c = -math.sin(math.radians(35)), s * math.cos(math.radians(35))
        frame = Matrix(((a, 0, -c, w / 2 - 0.45), (0, 1, 0, 0), (c, 0, a, -s * r), (0, 0, 0, 1)))
        with m.at(frame):
            m.prism(outline, -0.04, 0.04, "timber")
            if level == "near":
                for y in (0.6, 2.2):
                    m.box((r / 2, y, 0.06), (r - 0.2, 0.18, 0.05), "timber")
                m.beam((0.15, 0.75, 0.06), (r - 0.2, 2.05, 0.06), 0.14, "timber", depth=0.05)


def barn(m, level):
    """The back wing: the tall barn, vakwerk over white panels onto the yard with its two wide plank doors, closed
    brick to the outside and the gable ends, ventilation slits, an owl hole under each gable's apex."""
    w, l, eave = 9.0, 2 * HALF, 5.4
    rise = w / 2 * math.tan(math.radians(48))
    with wing(m, (-HALF + w / 2, 0, 0), math.pi):
        gabled_block(m, w, l, eave, rise - 0.14, "trim")
        out, yard, north, south = faces(w, l)
        # Brick skins the outside and both gables.
        m.box((w / 2 + 0.04, (0.5 + eave) / 2, 0), (0.08, eave - 0.5, l + 0.16), "brick", skip=("-x",))
        for end in (north, south):
            with m.at(facade_frame(end)):
                m.prism([(-w / 2 - 0.08, 0.5), (w / 2 + 0.08, 0.5), (w / 2 + 0.08, eave), (0, eave + rise - 0.1), (-w / 2 - 0.08, eave)],
                        0.0, 0.08, "brick")
                m.face([(-0.25, eave + rise * 0.55, 0.09), (0.25, eave + rise * 0.55, 0.09), (0, eave + rise * 0.55 + 0.45, 0.09)], "oak")
                for a in (-2.6, 0.0, 2.6):
                    quad(m, a - 0.08, 2.6, a + 0.08, 3.6, 0.09, "oak")
        with m.at(facade_frame(out)):
            for k in range(11):
                a = -12.5 + k * 2.5
                quad(m, a - 0.08, 2.8, a + 0.08, 3.8, 0.09, "oak")
        # The yard face between the side wings (the barn's local z runs against the world's).
        span = YARD_Z[1] - YARD_Z[0]
        mid = -(YARD_Z[0] + YARD_Z[1]) / 2
        face = part(yard, -mid)
        plan = {(0, k): "barn" for k in (2, 3, 4, 8, 9, 10)}
        plan[(0, 6)] = "window"
        vakwerk(m, face, span, [(0.5, eave)], level, plan, sparse=True, windows=[(0, 6, 2.9, 0.7, 0.9)],
                doors=[("barn", 2, 3, 0.05, 4.0), ("barn", 8, 3, 0.05, 4.0)])
        posts = [-span / 2 + 0.1 + k * (span - 0.2) / 13 for k in range(14)]
        gaps = [(-mid + posts[2] + 0.1, -mid + posts[5] - 0.1), (-mid + posts[8] + 0.1, -mid + posts[11] - 0.1)]
        plinth(m, w, l, 0.5, foot=FOOT, gaps={"-x": gaps})
        dark_roof(m, (0, eave, 0), w, l, rise, flat(level), overhang=0.4)


def farmhouse(m, level):
    """The north wing: the two-storey vakwerk farmhouse, front door and windows onto the yard, its back to the fields."""
    # A few centimetres shy of the court's outer line, so its back wall never shares a plane with the gables.
    w, eave = 6.94, 5.4
    rise = w / 2 * math.tan(PITCH)
    x0, x1 = -9.7, 10.9
    l, cx = x1 - x0, (x0 + x1) / 2
    with wing(m, (cx, 0, HALF - 0.06 - w / 2), math.pi / 2):
        gabled_block(m, w, l, eave, rise - 0.14, "trim")
        yard, out, _, _ = faces(w, l)
        span = YARD_X[1] - YARD_X[0]
        mid = (YARD_X[0] + YARD_X[1]) / 2 - cx
        storeys = [(0.6, 3.1), (3.1, eave)]
        # Yard face: its `right` runs toward local -z, the world's -x.
        plan = {(0, 2): "window", (0, 5): "door", (0, 8): "window", (0, 9): "window",
                (1, 2): "window", (1, 4): "window", (1, 6): "window", (1, 8): "window"}
        vakwerk(m, part(yard, -mid), span, storeys, level, plan, sparse=True,
                windows=[(s, b, 2.0 if s == 0 else 4.4, 0.78, 0.9) for (s, b), k in plan.items() if k == "window"],
                doors=[("door", 5, 1, 0.6, 2.0)])
        plan = {(0, 3): "window", (1, 3): "window", (1, 7): "window"}
        vakwerk(m, part(out, mid), span, storeys, level, plan, sparse=True,
                windows=[(s, b, 2.0 if s == 0 else 4.4, 0.78, 0.9) for (s, b), k in plan.items() if k == "window"])
        plinth(m, w, l, 0.6, foot=FOOT)
        side_roof(m, eave, w, rise, level, x0 - cx, YARD_X[0] - cx, YARD_X[1] - cx, x1 - cx)
        chimney(m, 0.0, mid + 2.5, eave + rise * 0.5, eave + rise + 0.8, level, "brick")


def stables(m, level):
    """The south wing: low marl stables with brick surrounds, split stable doors in green and small windows."""
    w, eave = 6.44, 3.8
    rise = w / 2 * math.tan(PITCH)
    x0, x1 = -8.0, 9.4
    l, cx = x1 - x0, (x0 + x1) / 2
    with wing(m, (cx, 0, -HALF + 0.06 + w / 2), -math.pi / 2):
        gabled_block(m, w, l, eave, rise - 0.14, "marl")
        yard, out, _, _ = faces(w, l)
        # Local z runs toward the world's -x: the yard face's `right` toward +x.
        mid = -((YARD_X[0] + YARD_X[1]) / 2 - cx)
        for k, along in enumerate((-5.6, -3.4, -1.0, 1.4, 3.6, 5.8)):
            a = along - mid
            if k in (1, 3, 5):
                door(m, yard, a, 0.5, 1.1, 2.0, level, mat="shutter", frame="brick")
                surround(m, yard, a, 1.5, 1.1, 2.0, flat(level))
            else:
                surround(m, yard, a, 2.0, 0.7, 0.6, flat(level))
                window(m, yard, a, 2.0, 0.7, 0.6, level, reveal="marl", panes=(3, 2))
        for along in (-4.5, 0.0, 4.5):
            surround(m, out, along + mid, 2.1, 0.6, 0.5, flat(level))
            window(m, out, along + mid, 2.1, 0.6, 0.5, level, reveal="marl", panes=(3, 2))
        plinth(m, w, l, 0.5, foot=FOOT)
        side_roof(m, eave, w, rise, level, cx - x1, cx - YARD_X[1], cx - YARD_X[0], cx - x0)


def side_roof(m, eave, w, rise, level, z0, z1, z2, z3):
    """A side wing's roof in its own frame: overhanging eaves over the yard stretch (z1 to z2), flush ends there, and
    narrower runs on (z0 to z1, z2 to z3) into the long wings' slopes, hidden under them, so nothing juts past a gable."""
    over, tuck = 0.35, -0.15
    dark_roof(m, (0, eave, (z1 + z2) / 2), w, z2 - z1, rise, flat(level), overhang=over, along=0.0)
    # The runs on lie in the same slopes, their eaves tucked inside the walls.
    k = (rise + 0.15) / (w / 2 + over)
    lift = k * (over - tuck)
    for a, b in ((z0, z1), (z2, z3)):
        dark_roof(m, (0, eave + lift, (a + b) / 2), w, b - a, rise - lift, "far", overhang=tuck, along=0.0)


def yard(m, level):
    """The cobbled yard and gateway, the dung heap in its brick pit, the pump by the farmhouse door."""
    x0, x1 = YARD_X
    z0, z1 = YARD_Z
    m.face([(x0, 0.03, z1), (x1, 0.03, z1), (x1, 0.03, z0), (x0, 0.03, z0)], "rock")
    m.face([(x1, 0.03, GATE_W / 2), (HALF, 0.03, GATE_W / 2), (HALF, 0.03, -GATE_W / 2), (x1, 0.03, -GATE_W / 2)], "rock")
    # The dung heap against the barn: a U of brick, the straw heaped inside.
    px, pz = x0 + 2.2, -3.0
    for dx, dz, sx, sz in ((0, -1.6, 4.0, 0.3), (0, 1.6, 4.0, 0.3), (-1.85, 0, 0.3, 3.5)):
        m.box((px + dx, 0.35, pz + dz), (sx, 0.7, sz), "brick", skip=("-y",))
    m.box((px + 0.1, 0.3, pz), (3.4, 0.6, 2.9), "thatch", skip=("-y",))
    m.box((px - 0.1, 0.75, pz), (2.4, 0.4, 2.0), "thatch", skip=("-y",))
    if level == "far":
        return
    # The pump.
    pump = (-1.2, 0, z1 - 1.0)
    m.box((pump[0], 0.7, pump[2]), (0.3, 1.4, 0.3), "iron")
    m.beam((pump[0], 1.1, pump[2] - 0.15), (pump[0], 1.0, pump[2] - 0.55), 0.08, "iron")
    m.beam((pump[0] + 0.15, 1.35, pump[2]), (pump[0] + 0.7, 1.6, pump[2]), 0.05, "iron")
    m.box((pump[0], 0.2, pump[2] - 0.7), (0.9, 0.4, 0.6), "rock")


def flat(level):
    """Surrounds lie flat on a court this big: their relief is lost at its size, their triangles are not."""
    return "mid" if level == "near" else level


def farm_court(level):
    m = Model()
    for build in (gatehouse, barn, farmhouse, stables):
        wing_model = Model()
        wing_model.materials = m.materials
        build(wing_model, level)
        merged(m, wing_model)
    yard(m, level)
    return m


FARM = [("buildings", "farm_court", "farmCourt-0", "Carree farmstead", farm_court)]
