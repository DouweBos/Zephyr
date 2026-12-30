# Aeolia's landmarks for make_buildings.py, each in its code model's frame: the smock mill, the lighthouse, the chapel,
# the belfry church and the village lamp post. The climbs' buildings are in buildings_climbs.py.
import math

from mathutils import Matrix, Vector

from buildings_climbs import CLIMBS
from buildings_kit import Model
from buildings_parts import Facade, arch_window, door, facade_frame, roof, window

TAU = 2 * math.pi


def octagon_faces(radius, phase=math.pi / 8):
    """An octagon's faces as Facades at ground level, the first facing +x, going round counter-clockwise from above."""
    apothem = radius * math.cos(math.pi / 8)
    out = []
    for k in range(8):
        a = k * TAU / 8
        normal = Vector((math.cos(a), 0, -math.sin(a)))
        out.append(Facade(normal * apothem, normal, Vector((0, 1, 0)).cross(normal)))
    return out


def windmill(level):
    """A Dutch smock mill (WindmillModel.swift's frame): a brick base, a railed timber stage on struts, a thatched
    octagonal smock with corner battens, a white cap ring, a boat-shaped thatched cap, the windshaft out to the hub at
    (0, 20.7, -4) where the app hangs the sails, and the tail pole down to its winch on the stage."""
    m = Model()
    stage, cap = 6.0, 19.5
    sides = 8
    with m.solid():
        m.loft([(-0.6, 4.5), (stage, 4.5)], sides, "brick", smooth=False, phase=math.pi / 8)
    faces = octagon_faces(4.5)
    # Ring k faces angle k*45 degrees: k = 6 faces +z (the tail side), k = 2 faces -z (the sails).
    door(m, faces[6], 0, level, wide=1.3, tall=2.3, fanlight=False)
    for k, y in ((6, 3.9), (0, 3.6), (2, 3.6), (4, 3.6), (1, 1.6), (5, 1.6)):
        window(m, faces[k], 0, y, 0.85, 1.1, level, reveal="brick", sill="rock")
    # The stage: an octagonal deck on struts, railed round.
    m.loft([(stage, 7.0), (stage + 0.3, 7.0)], sides, "timber", smooth=False, phase=math.pi / 8)
    if level != "far":
        for k in range(sides):
            a = k * TAU / sides + math.pi / 8
            rim = Vector((math.cos(a), 0, -math.sin(a)))
            m.beam(rim * 4.4 + Vector((0, stage - 2.8, 0)), rim * 6.6 + Vector((0, stage, 0)), 0.24, "timber")
        posts = 16 if level == "near" else 8
        for k in range(posts):
            a = k * TAU / posts + math.pi / 8
            rim = Vector((math.cos(a), 0, -math.sin(a)))
            nxt = Vector((math.cos(a + TAU / posts), 0, -math.sin(a + TAU / posts)))
            m.beam(rim * 6.85 + Vector((0, stage + 0.3, 0)), rim * 6.85 + Vector((0, stage + 1.35, 0)), 0.12, "timber")
            m.beam(rim * 6.85 + Vector((0, stage + 1.3, 0)), nxt * 6.85 + Vector((0, stage + 1.3, 0)), 0.1, "timber")
            if level == "near":
                m.beam(rim * 6.85 + Vector((0, stage + 0.8, 0)), nxt * 6.85 + Vector((0, stage + 0.8, 0)), 0.06, "timber")
    # The smock: thatch up its eight sides, battens down its corners, a few small windows.
    m.loft([(stage + 0.3, 4.1), (cap, 2.6)], sides, "thatch", smooth=False, phase=math.pi / 8)
    if level != "far":
        for k in range(sides):
            a = k * TAU / sides + math.pi / 8
            low = Vector((math.cos(a) * 4.12, stage + 0.3, -math.sin(a) * 4.12))
            high = Vector((math.cos(a) * 2.62, cap, -math.sin(a) * 2.62))
            m.beam(low, high, 0.16, "timber")
        for k, y in ((0, 10.0), (3, 14.5), (5, 12.0)):
            a = k * TAU / 8
            normal = Vector((math.cos(a), 0, -math.sin(a)))
            r = (4.1 - (y - stage) / (cap - stage) * 1.5) * math.cos(math.pi / 8) + 0.06
            right = Vector((0, 1, 0)).cross(normal)
            face = Facade(normal * r, normal, right)
            face.box(m, 0, y, 0.9, 1.1, 0.12, 0.08, "trim")
            face.box(m, 0, y, 0.66, 0.86, 0.04, 0.1, "glass")
    # The cap ring and the cap: boat-shaped along the windshaft, thatched over a timber curb.
    m.loft([(cap - 0.1, 2.95), (cap + 0.35, 2.95)], 16, "trim", phase=0.0)
    stations = [(3.1, 1.0, 1.1), (2.2, 2.4, 2.0), (0.4, 2.9, 2.5), (-1.6, 2.75, 2.35), (-3.0, 1.9, 1.8)]
    arc = 8 if level == "near" else 4
    rings = []
    for z, half, tall in stations:
        rings.append([Vector((half * math.cos(math.pi * k / arc), cap + 0.3 + tall * math.sin(math.pi * k / arc), z)) for k in range(arc + 1)])
    for a, b in zip(rings, rings[1:]):
        for k in range(arc):
            m.face([a[k], b[k], b[k + 1], a[k + 1]], "thatch", smooth=True)
    for ring, end in ((rings[0], 1), (rings[-1], -1)):
        pts = ring if end > 0 else list(reversed(ring))
        m.face(pts, "timber")
    m.box((0, cap + 0.32, 0.05), (5.2, 0.12, 6.2), "timber", skip=("+y",))
    # The windshaft and its hub.
    hub = Vector((0, cap + 1.2, -4.0))
    m.tube((0, cap + 0.95, -2.2), hub, 0.42, "iron", sides=10 if level != "far" else 6)
    m.tube(hub + Vector((0, 0, 0.35)), hub - Vector((0, 0, 0.35)), 0.75, "iron", sides=12 if level != "far" else 6)
    if level == "far":
        return m
    # The tail pole down to the stage, braced, its winch wheel at the foot.
    foot = Vector((0, stage + 1.4, 7.4))
    m.beam((0, cap + 0.4, 2.6), foot, 0.36, "timber")
    for x in (-1.6, 1.6):
        m.beam((x, cap - 0.4, 1.8), foot + Vector((0, 3.5, -1.2)), 0.18, "timber")
    m.beam(foot + Vector((-1.6, 1.0, -0.5)), foot + Vector((1.6, 1.0, -0.5)), 0.14, "timber")
    spokes = 8 if level == "near" else 4
    wheel = foot + Vector((0, 0, 0.25))
    for k in range(spokes):
        a, b = k * TAU / spokes, (k + 1) * TAU / spokes
        pa = wheel + Vector((0, math.sin(a), math.cos(a))) * 1.1
        pb = wheel + Vector((0, math.sin(b), math.cos(b))) * 1.1
        m.beam(pa, pb, 0.1, "timber")
        if level == "near":
            m.beam(wheel, pa, 0.06, "timber")
    return m


def lighthouse(level):
    """The lighthouse (its code model's frame): a whitewashed tower tapering up from a stone plinth, a red band, a
    corbelled gallery with an iron rail, the lantern glazed between iron bars under a red dome, a vane on top."""
    m = Model()
    sides = 24 if level == "near" else 16 if level == "mid" else 10
    m.loft([(-0.8, 2.85), (0.4, 2.85)], sides, "rock")
    with m.solid():
        m.loft([(0.4, 2.55), (7, 2.3), (12, 2.05), (19, 1.7)], sides, "wall")
    # The red band over the middle, a hair proud of the white.
    m.loft([(7.0, 2.32), (12.0, 2.07)], sides, "red", caps=False)
    face = Facade((0, 0, 2.55), (0, 0, 1), (1, 0, 0))
    door(m, face, 0, level, wide=1.0, tall=2.1, fanlight=False)
    for y, a in ((5.0, 0.0), (10.0, 2.2), (15.5, 4.1)):
        r = 2.55 - y / 19 * 0.85
        normal = Vector((math.sin(a), 0, math.cos(a)))
        right = Vector((0, 1, 0)).cross(normal)
        window(m, Facade(normal * r, normal, right), 0, y, 0.55, 0.9, level, sill="wall")
    # The gallery: corbels under a deck, an iron rail round it.
    m.loft([(18.6, 1.75), (19.0, 2.45), (19.4, 2.45)], sides, "wall", smooth=False)
    if level != "far":
        posts = 16 if level == "near" else 8
        for k in range(posts):
            a, b = k * TAU / posts, (k + 1) * TAU / posts
            pa, pb = Vector((math.cos(a), 0, math.sin(a))) * 2.35, Vector((math.cos(b), 0, math.sin(b))) * 2.35
            m.beam(pa + Vector((0, 19.4, 0)), pa + Vector((0, 20.4, 0)), 0.05, "iron")
            m.beam(pa + Vector((0, 20.4, 0)), pb + Vector((0, 20.4, 0)), 0.05, "iron")
            if level == "near":
                m.beam(pa + Vector((0, 19.9, 0)), pb + Vector((0, 19.9, 0)), 0.03, "iron")
    # The lantern: a low wall, glass between iron bars, a red dome, a ball and vane.
    m.loft([(19.4, 1.4), (19.9, 1.4)], 8, "red", smooth=False)
    m.loft([(19.9, 1.3), (21.6, 1.3)], 8, "lantern", smooth=False)
    if level != "far":
        for k in range(8):
            a = k * TAU / 8
            p = Vector((math.cos(a) * 1.32, 0, -math.sin(a) * 1.32))
            m.beam(p + Vector((0, 19.9, 0)), p + Vector((0, 21.6, 0)), 0.07, "iron")
    m.loft([(21.6, 1.6), (21.8, 1.55), (22.6, 1.1), (23.3, 0.45), (23.6, 0.08)], sides // 2 + 4, "red")
    if level != "far":
        m.loft([(23.55, 0.0), (23.6, 0.16), (23.9, 0.16), (23.95, 0.0)], 8, "iron")
        m.tube((0, 23.9, 0), (0, 25.0, 0), 0.03, "iron", sides=4)
        m.beam((-0.4, 24.6, 0), (0.4, 24.6, 0), 0.03, "iron")
    return m


def nave(m, length, width, height, rise, level, mat="wall", plinth=0.6, along_x=True):
    """A nave along x: its walls and gables one solid, a plinth, a tiled roof with the ridge along x."""
    with m.at(Matrix.Rotation(math.pi / 2, 4, "Y")):
        with m.solid():
            w = width / 2
            m.prism([(-w, -0.5), (w, -0.5), (w, height), (0, height + rise - 0.14), (-w, height)], -length / 2, length / 2, mat)
        m.box((0, (plinth - 1.0) / 2, 0), (width + 0.16, plinth + 1.0, length + 0.16), "rock", skip=("-y",))
        roof(m, (0, height, 0), width, length, rise, level, overhang=0.35)


def chapel(level):
    """The vineyards' chapel (LandmarkModels.makeChapel's frame): a plastered nave along x under a tiled roof,
    round-headed windows between buttresses, a bell-cote on the +x gable, a cross and an oculus over the door at -x."""
    m = Model()
    nave(m, 11, 6.5, 4.5, 3.2, level)
    for side in (-1, 1):
        face = Facade((0, 0, side * 3.25), (0, 0, side), (side, 0, 0))
        for along in (-3, 0, 3) if level != "far" else (-3, 3):
            if along == 0:
                if level == "near":
                    face.box(m, along, 1.5, 0.5, 3.0, 0.5, 0.45, "rock")
                continue
            arch_window(m, face, along, 1.4, 0.8, 2.3, level)
        for along in (-5.4, 5.4):
            if level != "far":
                face.box(m, along, 1.3, 0.6, 2.6, 0.5, 0.45, "rock")
    west = Facade((-5.5, 0, 0), (-1, 0, 0), (0, 0, 1))
    arch_window(m, west, 0, 0.3, 1.3, 2.7, level, glass="door", sill=None, deep=0.3)
    if level != "far":
        west.box(m, 0, 0.15, 1.9, 0.3, 0.9, 0.9, "rock")
        with m.at(Matrix.Translation((-5.5, 5.6, 0)) @ Matrix.Rotation(-math.pi / 2, 4, "Y")):
            ring = [(math.cos(TAU * k / 12) * 0.45, math.sin(TAU * k / 12) * 0.45, 0.03) for k in range(12)]
            m.face(ring, "glass")
            for a, b in zip(ring, ring[1:] + ring[:1]):
                m.beam((a[0], a[1], 0.05), (b[0], b[1], 0.05), 0.12, "rock", depth=0.12)
    # The bell-cote: two piers, an arch, a bell, a little roof.
    for z in (-0.7, 0.7):
        m.box((5.3, 8.4, z), (0.5, 1.8, 0.4), "rock")
    m.box((5.3, 9.45, 0), (0.55, 0.35, 1.9), "rock")
    m.loft([(8.4, 0.36, (5.3, 8.4, 0)), (8.6, 0.33, (5.3, 8.6, 0)), (9.15, 0.13, (5.3, 9.15, 0))], 10, "iron")
    with m.at(Matrix.Translation((5.3, 9.62, 0)) @ Matrix.Rotation(math.pi / 2, 4, "Y")):
        roof(m, (0, 0, 0), 1.9, 0.7, 0.6, "mid" if level == "near" else level, overhang=0.15, ridge_cap=False)
    m.tube((-5.6, 7.5, 0), (-5.6, 9.0, 0), 0.06, "iron", sides=6)
    m.box((-5.6, 8.55, 0), (0.08, 0.08, 0.75), "iron")
    return m


def belfry(level):
    """The town church (LandmarkModels.makeBelfry's frame): a plastered nave along x between stone buttresses, tall
    round-headed windows, a round apse at -x, and at +x a stone tower with a clock, louvred belfry openings, a
    cornice and a slated broach spire with its cross; the door in the tower's -z face."""
    m = Model()
    nave(m, 22, 10, 8.5, 5, level)
    for side in (-1, 1):
        face = Facade((0, 0, side * 5), (0, 0, side), (side, 0, 0))
        for k in range(5):
            arch_window(m, face, (k - 2) * 3.8, 2.6, 1.4, 4.4, level)
        if level != "far":
            for k in range(6):
                face.box(m, (k - 2.5) * 3.8, 2.6, 0.7, 5.6, 0.9, 0.85, "rock")
                face.box(m, (k - 2.5) * 3.8, 5.6, 0.55, 0.9, 0.6, 0.6, "rock")
    # The apse, its conical roof.
    with m.solid():
        m.loft([(-0.5, 4.2, (-11, -0.5, 0)), (7.0, 4.2, (-11, 7.0, 0))], 16 if level != "far" else 8, "wall", smooth=False)
    m.loft([(7.0, 4.65, (-11, 7.0, 0)), (10.6, 0.1, (-11, 10.6, 0))], 16 if level != "far" else 8, "roof", smooth=False)
    # The tower.
    t = Vector((13.5, 0, 0))
    with m.solid():
        m.box(t + Vector((0, 10.75, 0)), (6, 23.5, 6), "rock")
    m.box(t + Vector((0, 22.75, 0)), (6.9, 0.5, 6.9), "rock")
    if level != "far":
        for sx in (-1, 1):
            for sz in (-1, 1):
                m.box(t + Vector((sx * 2.85, 4.5, sz * 2.85)), (0.7, 10, 0.7), "rock")
    for normal, right in (((1, 0, 0), (0, 0, -1)), ((-1, 0, 0), (0, 0, 1)), ((0, 0, 1), (1, 0, 0)), ((0, 0, -1), (-1, 0, 0))):
        n = Vector(normal)
        face = Facade(t + n * 3, n, Vector(right))
        for along in (-1.2, 1.2):
            arch_window(m, face, along, 17.6, 1.1, 3.4, level, glass="timber" if level == "near" else "iron", sill="rock")
        if level != "far":
            # The clock: a white dial, its hands, above the nave's ridge.
            with m.at(facade_frame_of(face, 0, 14.6)):
                dial = [(math.cos(TAU * k / 16) * 1.0, math.sin(TAU * k / 16) * 1.0, 0.05) for k in range(16)]
                m.face(dial, "trim")
                m.box((0, 0.3, 0.08), (0.08, 0.6, 0.03), "iron")
                m.box((0.22, -0.1, 0.08), (0.45, 0.07, 0.03), "iron", rot=Matrix.Rotation(-0.5, 3, "Z"))
        if normal[2] < 0:
            door(m, face, 0, level, wide=1.3, tall=2.6)
        elif normal[0] >= 0:
            arch_window(m, face, 0, 8.4, 0.7, 2.4, level)
    # The broach spire: an octagon rising off the tower's square, its cross on top.
    spire = [(23.0, 3.25), (25.0, 2.6), (34.0, 0.05)]
    m.loft([(y, r, t + Vector((0, y, 0))) for y, r in spire], 8, "iron", smooth=False, phase=math.pi / 8)
    m.tube(t + Vector((0, 33.6, 0)), t + Vector((0, 36.0, 0)), 0.06, "iron", sides=6)
    m.box(t + Vector((0, 35.3, 0)), (0.9, 0.08, 0.08), "iron")
    return m


def facade_frame_of(face, along, y):
    return facade_frame(Facade(face.point(along, y, 0), face.normal, face.right))


def lamp_post(level):
    """A village lamp post (SceneryModels.lampPost's frame): a cast-iron post on a fluted foot, a curled bracket out
    to a lantern at (1.5, 4.6, 0) whose glass glows at night."""
    m = Model()
    sides = 10 if level == "near" else 5
    m.loft([(-0.3, 0.16), (0.25, 0.16), (0.32, 0.12), (0.6, 0.09), (0.66, 0.11), (0.72, 0.08), (4.5, 0.055), (4.6, 0.08), (4.7, 0.05)],
           sides, "iron")
    # The bracket: an arm curving up and out, a scroll beneath it.
    steps = 6 if level == "near" else 2
    arm = [Vector((1.5 * k / steps, 4.5 + 0.35 * math.sin(math.pi / 2 * k / steps), 0)) for k in range(steps + 1)]
    for a, b in zip(arm, arm[1:]):
        m.tube(a, b, 0.035, "iron", sides=6 if level == "near" else 4, caps=False)
    if level == "near":
        scroll = [Vector((0.05 + 0.4 * (1 - math.cos(t)), 4.2 + 0.3 * math.sin(t), 0)) for t in (k * 0.45 for k in range(8))]
        for a, b in zip(scroll, scroll[1:]):
            m.tube(a, b, 0.02, "iron", sides=4, caps=False)
    # The lantern: a cap, four panes, a base, hung from the arm's end.
    c = Vector((1.5, 0, 0))
    m.loft([(4.85, 0.02, c + Vector((0, 4.85, 0))), (4.62, 0.26, c + Vector((0, 4.62, 0))), (4.56, 0.24, c + Vector((0, 4.56, 0)))],
           4, "iron", smooth=False, phase=math.pi / 4)
    m.loft([(4.56, 0.17, c + Vector((0, 4.56, 0))), (4.18, 0.12, c + Vector((0, 4.18, 0)))], 4, "lamp", smooth=False, phase=math.pi / 4)
    m.loft([(4.18, 0.14, c + Vector((0, 4.18, 0))), (4.1, 0.08, c + Vector((0, 4.1, 0)))], 4, "iron", smooth=False, phase=math.pi / 4)
    return m


LANDMARKS = [
    ("buildings", "smock_mill", "windmill-0", "Smock mill", windmill),
    ("buildings", "lighthouse", "lighthouse-0", "Lighthouse", lighthouse),
    ("buildings", "chapel", "chapel-0", "Vineyard chapel", chapel),
    ("buildings", "church", "belfry-0", "Town church", belfry),
    ("props", "lamp_post", "lampPost-0", "Village lamp post", lambda level: None if level == "far" else lamp_post(level)),
] + CLIMBS
