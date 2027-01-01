# Heuvelland's church, wayside cross and field chapel for make_buildings.py (South Limburg). Each faces +x: the
# church's west tower and door, the cross's corpus, the chapel's grilled arch.
import math

from mathutils import Matrix, Vector

from buildings_kit import Model
from buildings_parts import arch_window, gabled_block, roof
from heuvelland_kit import arch_ring, dark_roof, door, facade, plinth, quoins, surround, window

TAU = 2 * math.pi


def turned_to_x():
    """Models built facing +z, turned so their front faces +x (local z runs to world +x, local x to world -z)."""
    return Matrix.Rotation(math.pi / 2, 4, "Y")


def marl_church(level):
    """A Limburg village church: a marl nave between stepped buttresses with round-arched windows in grey stone rings,
    a five-sided apse at the east, a brick sacristy against the choir; at the west a square marl tower in stages,
    clock dials, paired louvred belfry openings, a stone cornice and a slated eight-sided needle spire with its cross."""
    m = Model()
    w, eave = 9.0, 8.0
    rise = w / 2 * math.tan(math.radians(50))
    n0, n1 = -9.5, 7.0
    l = n1 - n0
    with m.at(Matrix.Translation(((n0 + n1) / 2, 0, 0)) @ turned_to_x()):
        gabled_block(m, w, l, eave, rise - 0.14, "marl")
        south, north = facade((w / 2, 0, 0), (1, 0, 0), (0, 0, -1)), facade((-w / 2, 0, 0), (-1, 0, 0), (0, 0, 1))
        for face in (south, north):
            for k in range(4):
                along = -5.9 + k * 3.9
                if face is north and k == 0:
                    continue  # behind the sacristy
                arch_window(m, face, along, 2.8, 1.3, 3.6, level, segments=4 if level == "near" else 3)
                arch_ring(m, face, along, 2.8, 1.3, 3.6, ring_level(level), mat="rock", ring=0.25, segments=6)
            if level != "far":
                for k in range(5):
                    along = -7.85 + k * 3.9
                    with m.at(face_frame(face, along)):
                        m.box((0, 2.2, 0.35), (0.7, 4.4, 0.7), "marl", skip=("-y", "-z"))
                        m.box((0, 5.2, 0.2), (0.6, 1.8, 0.4), "marl", skip=("-y", "-z"))
        plinth(m, w, l, 0.6)
        dark_roof(m, (0, eave, 0), w, l, rise, level, overhang=0.3)
    # The apse: five sides of an octagon off the nave's east end, a slated roof rising into the nave's.
    apse_r, apse_h = 3.9, 7.0
    c = Vector((n0, 0, 0))
    with m.solid():
        m.loft([(-0.5, apse_r, c + Vector((0, -0.5, 0))), (apse_h, apse_r, c + Vector((0, apse_h, 0)))], 8, "marl", smooth=False,
               phase=math.pi / 8)
    m.loft([(apse_h - 0.1, apse_r + 0.35, c + Vector((0, apse_h - 0.1, 0))), (apse_h + 4.6, 0.05, c + Vector((0, apse_h + 4.6, 0)))],
           8, "anthracite", smooth=False, phase=math.pi / 8)
    m.loft([(-1.0, apse_r + 0.08, c + Vector((0, -1.0, 0))), (0.6, apse_r + 0.08, c + Vector((0, 0.6, 0)))], 8, "rock", smooth=False,
           phase=math.pi / 8)
    apothem = apse_r * math.cos(math.pi / 8)
    for a in (math.pi, math.pi * 0.75, math.pi * 1.25):
        normal = Vector((math.cos(a), 0, -math.sin(a)))
        face = facade(c + normal * apothem, normal, Vector((0, 1, 0)).cross(normal))
        arch_window(m, face, 0, 2.8, 1.0, 3.0, level, segments=6 if level == "near" else 3)
        arch_ring(m, face, 0, 2.8, 1.0, 3.0, ring_level(level), mat="rock", ring=0.22, segments=6)
    sacristy(m, level)
    tower(m, n1, level)
    return m


def ring_level(level):
    """Stone rings lie flat on the church: their relief is a few centimetres, their segments many."""
    return "mid" if level == "near" else level


def face_frame(face, along):
    from buildings_parts import facade_frame
    return facade_frame(facade(face.point(along, 0, 0), face.normal, face.right))


def sacristy(m, level):
    """A brick sacristy against the choir's north side, its own small slated gable."""
    # Between the nave's two easternmost buttresses.
    x, z, w, l, eave = -7.15, 6.2, 2.8, 3.3, 3.4
    with m.at(Matrix.Translation((x, 0, z))):
        gabled_block(m, w, l, eave, 1.6, "brick")
        end = facade((0, 0, l / 2), (0, 0, 1), (1, 0, 0))
        window(m, end, 0, 1.9, 0.6, 0.8, level, reveal="brick", panes=(2, 2), sill="rock")
        side = facade((-w / 2, 0, 0), (-1, 0, 0), (0, 0, 1))
        door(m, side, 0.3, 0.3, 0.9, 2.0, level, frame="rock")
        plinth(m, w, l, 0.3)
        dark_roof(m, (0, eave, 0), w, l, 1.6, level, overhang=0.2)


def tower(m, x0, level):
    """The west tower: a square marl shaft in three stages with grey stone bands and quoins, the west door in a stone
    arch, a lancet above it, clock dials, paired louvred belfry openings, a cornice, and the needle spire."""
    s, top = 6.4, 19.2
    t = Vector((x0 + s / 2 - 0.2, 0, 0))
    with m.solid():
        m.box(t + Vector((0, (top - 0.5) / 2, 0)), (s, top + 0.5, s), "marl")
    m.box(t + Vector((0, -0.2, 0)), (s + 0.14, 1.6, s + 0.14), "rock", skip=("-y",))
    for y in (8.0, 14.2):
        m.box(t + Vector((0, y, 0)), (s + 0.16, 0.3, s + 0.16), "rock")
    m.box(t + Vector((0, top + 0.15, 0)), (s + 0.5, 0.5, s + 0.5), "rock")
    for sx in (-1, 1):
        for sz in (-1, 1):
            quoins(m, t.x + sx * s / 2, sz * s / 2, sx, sz, 0.6, top - 0.1, ring_level(level), mat="rock", course=1.0, long=0.7, short=0.4)
    for normal, right in (((1, 0, 0), (0, 0, -1)), ((0, 0, 1), (1, 0, 0)), ((0, 0, -1), (-1, 0, 0)), ((-1, 0, 0), (0, 0, 1))):
        n = Vector(normal)
        face = facade(t + n * (s / 2), n, Vector(right))
        for along in (-1.15, 1.15):
            # Louvres where they're seen; toward the nave's roof the openings stay dark.
            louvres = level == "near" and normal[0] >= 0
            arch_window(m, face, along, 15.2, 0.95, 3.0, level, glass="timber" if louvres else "iron", sill="rock",
                        segments=6 if level == "near" else 3)
        arch_ring(m, face, -1.15, 15.2, 0.95, 3.0, ring_level(level), mat="rock", ring=0.2, segments=5)
        arch_ring(m, face, 1.15, 15.2, 0.95, 3.0, ring_level(level), mat="rock", ring=0.2, segments=5)
        if normal[0] >= 0 and level != "far":
            from buildings_parts import facade_frame
            with m.at(facade_frame(facade(face.point(0, 12.0, 0), face.normal, face.right))):
                dial = [(math.cos(TAU * k / 16) * 0.95, math.sin(TAU * k / 16) * 0.95, 0.05) for k in range(16)]
                m.face(dial, "trim")
                m.box((0, 0.28, 0.08), (0.07, 0.56, 0.03), "iron")
                m.box((0.2, -0.08, 0.08), (0.42, 0.07, 0.03), "iron", rot=Matrix.Rotation(-0.5, 3, "Z"))
        if normal[0] > 0:
            door(m, face, 0, 0.6, 1.6, 3.2, level, mat="door", frame="rock", arched=True)
            arch_ring(m, face, 0, 0.6, 1.6, 3.2, ring_level(level), mat="rock", ring=0.35, segments=7, keystone="rock")
            arch_window(m, face, 0, 5.6, 0.8, 2.2, level, segments=6 if level == "near" else 3)
            arch_ring(m, face, 0, 5.6, 0.8, 2.2, ring_level(level), mat="rock", ring=0.2, segments=5)
        elif normal[2] != 0:
            arch_window(m, face, 0, 9.6, 0.5, 1.5, level, segments=4 if level == "near" else 3)
    # The needle: eight slated sides broaching off the square, a ball and the cross.
    spire = [(top + 0.4, 3.5), (top + 1.7, 2.35), (33.2, 0.05)]
    m.loft([(y, r, t + Vector((0, y, 0))) for y, r in spire], 8, "iron", smooth=False, phase=math.pi / 8)
    if level != "far":
        m.loft([(32.7, 0.0, t + Vector((0, 32.7, 0))), (32.95, 0.18, t + Vector((0, 32.95, 0))),
                (33.25, 0.0, t + Vector((0, 33.25, 0)))], 8, "iron")
    m.tube(t + Vector((0, 32.9, 0)), t + Vector((0, 35.2, 0)), 0.06, "iron", sides=6)
    m.box(t + Vector((0, 34.5, 0)), (0.08, 0.08, 0.95), "iron")


def wayside_cross(level):
    """A Limburg wegkruis: a tarred oak cross on a stepped stone base, a white corpus, the INRI board, and a little
    zinc-capped roof over the arms."""
    m = Model()
    with m.at(turned_to_x()):
        m.box((0, -0.15, 0), (0.95, 0.75, 0.95), "rock", skip=("-y",))
        m.box((0, 0.35, 0), (0.62, 0.3, 0.62), "rock", skip=("-y",))
        m.box((0, 2.29, 0), (0.17, 3.58, 0.15), "oak", skip=("-y",))
        m.box((0, 3.05, 0), (1.55, 0.14, 0.13), "oak")
        # The roof: two boards pitched over the arms, zinc on top, oak fascia at the front.
        for sx in (-1, 1):
            a, b = Vector((0, 4.1, 0)), Vector((sx * 0.86, 3.64, 0))
            d = b - a
            rot = Vector((1, 0, 0)).rotation_difference(d.normalized()).to_matrix()
            m.box((a + b) / 2 + Vector((0, 0, 0.06)), (d.length + 0.05, 0.04, 0.42), "iron", rot=rot)
            if level != "far":
                m.box((a + b) / 2 + Vector((0, -0.05, 0.28)), (d.length, 0.09, 0.03), "oak", rot=rot)
        if level == "far":
            return m
        corpus(m, level)
        m.box((0, 3.3, 0.09), (0.3, 0.13, 0.02), "trim")
        m.box((0, 1.7, 0.09), (0.22, 0.05, 0.08), "oak")
    return m


def corpus(m, level):
    """The corpus, simplified and white: head bowed to its right, arms along the beam, torso, loincloth, legs crossed
    at the feet on their block."""
    z = 0.11
    sides = 8 if level == "near" else 5
    # The head, round and bowed forward and to its right, just under the hands.
    head, r = Vector((0.035, 3.07, z + 0.03)), 0.075
    rings = 6 if level == "near" else 3
    m.loft([(0, r * math.sin(math.pi * k / rings), head + Vector((0, -r * math.cos(math.pi * k / rings), 0))) for k in range(rings + 1)],
           sides, "trim")
    m.loft([(2.45, 0.075, (0, 2.45, z)), (2.7, 0.095, (0, 2.7, z)), (2.92, 0.115, (0, 2.92, z)), (2.99, 0.05, (0, 2.99, z))], sides, "trim")
    for sx in (-1, 1):
        m.tube((sx * 0.1, 2.95, z), (sx * 0.38, 3.03, z - 0.02), 0.035, "trim", sides=5)
        m.tube((sx * 0.38, 3.03, z - 0.02), (sx * 0.66, 3.1, z - 0.04), 0.03, "trim", sides=5)
        m.tube((sx * 0.06, 2.4, z), (sx * 0.05, 2.02, z + 0.04), 0.045, "trim", sides=5)
        m.tube((sx * 0.05, 2.02, z + 0.04), (sx * 0.015, 1.76, z), 0.035, "trim", sides=5)
    m.box((0, 2.42, z), (0.25, 0.16, 0.13), "trim")


def field_chapel(level):
    """A veldkapel: a tiny brick shrine on a marl plinth with marl quoins, its gable front opened by a round arch in a
    marl ring behind an iron grille, a limewashed niche with the altar and a white Madonna, slated roof, iron cross."""
    m = Model()
    w, l, eave = 3.0, 3.6, 2.6
    rise = w / 2 * math.tan(math.radians(52))
    with m.at(turned_to_x()):
        # Its ridge runs front to back, the gable to the front.
        gabled_block(m, w, l, eave, rise - 0.12, "brick")
        for sx in (-1, 1):
            for sz in (-1, 1):
                quoins(m, sx * w / 2, sz * l / 2, sx, sz, 0.45, eave, level, mat="marl", course=0.36, long=0.42, short=0.24)
        plinth(m, w, l, 0.45, mat="marl", foot=-0.6)
        # A roof this small takes its tiles from the shader alone: stepped courses would read as planks.
        roof(m, (0, eave, 0), w, l, rise, "mid" if level == "near" else level, overhang=0.2, mat="anthracite", verge="oak", ridge_cap=False)
        front = facade((0, 0, l / 2), (0, 0, 1), (1, 0, 0))
        from buildings_parts import arch_outline, facade_frame
        outline = arch_outline(0, 0.45, 1.2, 2.1, 7)
        with m.at(facade_frame(front)):
            if level == "near":
                m.carve(lambda c: c.prism(outline, -1.1, 0.1, "trim"))
                m.face([(x, y, -1.0) for x, y in outline], "trim")
            else:
                m.face([(x, y, 0.02) for x, y in outline], "oak")
            if level != "far":
                for k in range(7):
                    x = -0.45 + k * 0.15
                    top = 0.45 + 2.1 - 0.6 + math.sqrt(max(0.0, 0.36 - x * x)) - 0.04
                    m.box((x, (0.5 + top) / 2, -0.1), (0.025, top - 0.5, 0.025), "iron")
                for y in (0.9, 1.9):
                    m.box((0, y, -0.1), (1.1, 0.035, 0.03), "iron")
        arch_ring(m, front, 0, 0.45, 1.2, 2.1, level, mat="marl", ring=0.22, segments=7, keystone="marl")
        if level == "near":
            m.box((0, 0.95, l / 2 - 0.82), (0.8, 0.5, 0.35), "marl")
            m.loft([(1.2, 0.09, (0, 1.2, l / 2 - 0.8)), (1.55, 0.06, (0, 1.55, l / 2 - 0.8)), (1.62, 0.0, (0, 1.62, l / 2 - 0.8))], 8, "trim")
            m.loft([(1.6, 0.0, (0, 1.6, l / 2 - 0.8)), (1.65, 0.05, (0, 1.65, l / 2 - 0.8)), (1.74, 0.0, (0, 1.74, l / 2 - 0.8))], 6, "trim")
        m.tube((0, eave + rise - 0.1, l / 2 + 0.05), (0, eave + rise + 0.6, l / 2 + 0.05), 0.03, "iron", sides=5)
        m.box((0, eave + rise + 0.42, l / 2 + 0.05), (0.36, 0.05, 0.05), "iron")
    return m


SACRED = [
    ("buildings", "marl_church", "villageChurch-0", "Limburg village church", marl_church),
    ("buildings", "wayside_cross", "waysideCross-0", "Wayside cross", wayside_cross),
    ("buildings", "field_chapel", "waysideCross-1", "Field chapel", field_chapel),
]
