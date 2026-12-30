# The classic climbs' key buildings for make_buildings.py, each in its code model's frame: the Alps' chapel on its
# terrace, the chalet, and the Ventoux-style weather station. Their stone, timber and tiles take the island's own
# materials in the ride engine (paint.wgsl's climb palette).
import math

from mathutils import Matrix, Vector

from buildings_kit import Model
from buildings_parts import Facade, arch_window, chimney, door, gabled_block, roof, window

TAU = 2 * math.pi


def alpine_chapel(level):
    """An alpine chapel (ClimbFeatureModels.alpineChapel's frame, fronts toward -x): a stone nave along x on a walled
    terrace, round-headed windows, a square tower at -x with louvred openings under a bell-cast spire and its cross."""
    m = Model()
    with m.at(Matrix.Translation((1.5, 0, 0)) @ Matrix.Rotation(math.pi / 2, 4, "Y")):
        with m.solid():
            m.prism([(-3.5, -0.5), (3.5, -0.5), (3.5, 4.9), (0, 7.76), (-3.5, 4.9)], -6, 6, "rock")
        roof(m, (0, 4.9, 0), 7, 12, 3.0, level, overhang=0.45, verge="timber")
    # The terrace, walled down the slope, a coping round its top.
    m.box((-0.5, -5.6, 0), (17, 11, 10), "rock", skip=("-y",))
    if level != "far":
        for z in (-5.05, 5.05):
            m.box((-0.5, -0.05, z), (17.1, 0.2, 0.3), "rock")
        for x in (-9.05, 8.05):
            m.box((x, -0.05, 0), (0.3, 0.2, 10.4), "rock")
    for side in (-1, 1):
        face = Facade((1.5, 0, side * 3.5), (0, 0, side), (side, 0, 0))
        for along in (-3, 0.5, 4):
            arch_window(m, face, side * along, 1.9, 0.7, 2.3, level, segments=5)
    east = Facade((7.5, 0, 0), (1, 0, 0), (0, 0, -1))
    arch_window(m, east, 0, 5.3, 0.6, 1.2, level, segments=5)
    # The tower: its shaft, louvred belfry openings, a cornice, the spire flaring out at its foot.
    t = Vector((-5.8, 0, 0))
    with m.solid():
        m.box(t + Vector((0, 6.5, 0)), (3.4, 14, 3.4), "rock")
    for n, r in (((-1, 0, 0), (0, 0, 1)), ((0, 0, 1), (1, 0, 0)), ((0, 0, -1), (-1, 0, 0)), ((1, 0, 0), (0, 0, -1))):
        face = Facade(t + Vector(n) * 1.7, Vector(n), Vector(r))
        if n[0] <= 0:
            arch_window(m, face, 0, 10.8, 0.9, 1.7, level, glass="timber" if level == "near" else "iron", segments=5)
        else:
            arch_window(m, face, 0, 11.0, 0.7, 1.4, level, glass="timber" if level == "near" else "iron", segments=5)
    m.box(t + Vector((0, 13.4, 0)), (3.8, 0.3, 3.8), "rock")
    m.loft([(13.5, 2.75, t + Vector((0, 13.5, 0))), (14.3, 1.9, t + Vector((0, 14.3, 0))), (20.0, 0.04, t + Vector((0, 20.0, 0)))],
           4, "iron", smooth=False, phase=math.pi / 4)
    m.tube(t + Vector((0, 19.6, 0)), t + Vector((0, 21.4, 0)), 0.06, "iron", sides=6)
    m.box(t + Vector((0, 20.9, 0)), (0.08, 0.08, 0.8), "iron")
    door(m, Facade(t + Vector((-1.7, 0, 0)), (-1, 0, 0), (0, 0, 1)), 0, level, wide=1.1, tall=2.3, fanlight=False)
    return m


def chalet(level):
    """The Alps' chalet (ClimbHouseModels.chalet's frame, the front toward +x): a stone ground floor, a timber storey
    and gables, a slatted balcony on brackets along the front, shuttered windows, a broad roof on purlins."""
    m = Model()
    w, l, rise = 10.0, 13.0, 5.2
    with m.solid():
        m.box((0, 0.9, 0), (w, 3.8, l), "rock")
    gabled_block(m, w - 0.1, l - 0.1, 6.0, rise - 0.5, "timber", base=2.8)
    front = Facade((w / 2, 0, 0), (1, 0, 0), (0, 0, -1))
    back = Facade((-w / 2, 0, 0), (-1, 0, 0), (0, 0, 1))
    door(m, front, -l * 0.3, level, fanlight=False)
    for along in (-4.0, -1.4, 1.2, 3.8):
        if abs(along + l * 0.3) > 1:
            window(m, front, along, 1.5, 0.9, 1.1, level, shutters=True, reveal="rock")
    for along in (-4.7, -2.35, 0.0, 2.35, 4.7):
        window(m, front, along, 4.6, 1.0, 1.4, level, shutters=True, reveal="timber", sill="timber")
    for along in (-3.5, 0.0, 3.5):
        window(m, back, along, 4.6, 0.9, 1.2, level, shutters=True, reveal="timber", sill="timber")
        window(m, back, along, 1.5, 0.8, 0.9, level, reveal="rock")
    for side in (-1, 1):
        end = Facade((0, 0, side * l / 2), (0, 0, side), (side, 0, 0))
        for along in (-2.6, 2.6):
            window(m, end, along, 4.6, 1.0, 1.3, level, shutters=True, reveal="timber", sill="timber")
            window(m, end, along, 1.5, 0.9, 1.0, level, shutters=True, reveal="rock")
        window(m, end, 0, 7.6, 0.8, 1.0, level, reveal="timber", sill="timber")
    balcony(m, w / 2, 3.15, l - 1.2, level)
    roof(m, (0, 6.0, 0), w, l, rise, level, overhang=1.2, verge="timber", thickness=0.22)
    if level != "far":
        # Purlins out under the verges, their ends showing.
        for side in (-1, 1):
            for x in (-w * 0.3, 0.0, w * 0.3):
                y = 6.0 + rise - (rise + 0.15) * abs(x) / (w / 2 + 1.2) - 0.4
                m.box((x, y, side * (l / 2 + 0.6)), (0.22, 0.26, 1.5), "timber")
    chimney(m, -w * 0.18, l * 0.25, 6.0 + rise * 0.4, 6.0 + rise + 0.8, level, "rock")
    return m


def balcony(m, x, y, length, level):
    """A timber balcony off the front at `x`: its floor on brackets, posts, a rail and slatted boards."""
    depth = 1.3
    outer = x + depth
    m.box((x + depth / 2, y, 0), (depth, 0.16, length), "timber")
    if level == "far":
        m.box((outer, y + 0.55, 0), (0.05, 1.0, length), "timber")
        return
    m.box((outer, y + 1.05, 0), (0.12, 0.1, length + 0.1), "timber")
    if level == "mid":
        m.box((outer, y + 0.55, 0), (0.05, 0.9, length), "timber")
        return
    m.box((outer, y + 0.18, 0), (0.1, 0.08, length), "timber")
    for k in range(int(length / 0.24)):
        z = -length / 2 + 0.12 + k * 0.24
        m.box((outer, y + 0.6, z), (0.03, 0.82, 0.15), "timber", skip=("+y", "-y"))
    for z in [-length / 2 + 0.1 + k * (length - 0.2) / 5 for k in range(6)]:
        m.box((outer, y + 0.55, z), (0.12, 1.1, 0.12), "timber")
        m.beam((x + 0.05, y - 1.0, z), (outer - 0.1, y - 0.06, z), 0.12, "timber")


def weather_station(level):
    """The summit's weather station (ClimbFeatureModels.summitTower's frame, its door toward -x): a two-storey block
    with a parapet, a white drum tower with slit windows, a railed gallery, a glazed ring under a radome, and the
    lattice mast banded red and white with its dishes and aerial."""
    m = Model()
    with m.solid():
        m.box((4, 3.5, 0), (18, 8, 13), "wall")
    m.box((4, -0.6, 0), (18.4, 2, 13.4), "rock", skip=("-y",))
    if level != "far":
        m.box((4, 7.65, 6.4), (18, 0.6, 0.25), "wall")
        m.box((4, 7.65, -6.4), (18, 0.6, 0.25), "wall")
        m.box((12.9, 7.65, 0), (0.25, 0.6, 13), "wall")
        m.box((9, 8.6, 2), (3, 2.2, 3), "wall")
    for side in (-1, 1):
        face = Facade((4, 0, side * 6.5), (0, 0, side), (side, 0, 0))
        for k in range(6):
            along = -7 + k * 2.8
            for y in (1.6, 4.8):
                window(m, face, along, y, 1.4, 1.2, level, sill="wall", bars=False)
    east = Facade((13, 0, 0), (1, 0, 0), (0, 0, -1))
    for along in (-3.5, 0, 3.5):
        for y in (1.6, 4.8):
            window(m, east, along, y, 1.4, 1.2, level, sill="wall", bars=False)
    sides = 24 if level == "near" else 16 if level == "mid" else 10
    c = Vector((-3, 0, 0))
    with m.solid():
        m.loft([(-0.5, 4.5, c + Vector((0, -0.5, 0))), (26.0, 3.8, c + Vector((0, 26.0, 0)))], sides, "wall")
    door(m, Facade(c + Vector((-4.5, 0, 0)), (-1, 0, 0), (0, 0, 1)), 0, level, wide=1.6, tall=2.4)
    if level != "far":
        m.box(c + Vector((-5.2, 3.2, 0)), (1.6, 0.2, 2.6), "wall")
    for k, y in enumerate((9.0, 13.5, 18.0, 22.5)):
        a = k * 1.7
        normal = Vector((math.cos(a), 0, math.sin(a)))
        r = 4.5 - (y + 0.5) / 26.5 * 0.7
        window(m, Facade(c + normal * r, normal, Vector((0, 1, 0)).cross(normal)), 0, y, 0.5, 1.6, level, sill="wall")
    # The gallery: a deck with an iron rail; above it the glazed ring and the radome.
    m.loft([(25.8, 3.9, c + Vector((0, 25.8, 0))), (26.0, 5.2, c + Vector((0, 26.0, 0))), (26.4, 5.2, c + Vector((0, 26.4, 0)))],
           sides, "wall", smooth=False)
    if level != "far":
        posts = 16 if level == "near" else 10
        for k in range(posts):
            a, b = k * TAU / posts, (k + 1) * TAU / posts
            pa = c + Vector((math.cos(a), 0, math.sin(a))) * 5.1
            pb = c + Vector((math.cos(b), 0, math.sin(b))) * 5.1
            m.beam(pa + Vector((0, 26.4, 0)), pa + Vector((0, 27.5, 0)), 0.06, "iron")
            m.beam(pa + Vector((0, 27.5, 0)), pb + Vector((0, 27.5, 0)), 0.06, "iron")
    m.loft([(26.4, 3.9, c + Vector((0, 26.4, 0))), (28.6, 3.9, c + Vector((0, 28.6, 0)))], sides, "glass", caps=False)
    if level != "far":
        for k in range(12):
            a = k * TAU / 12
            p = c + Vector((math.cos(a) * 3.93, 0, math.sin(a) * 3.93))
            m.beam(p + Vector((0, 26.4, 0)), p + Vector((0, 28.6, 0)), 0.1, "iron")
    dome = [(28.6 + 2.2 * math.sin(math.pi / 2 * k / 6), 4.1 * math.cos(math.pi / 2 * k / 6)) for k in range(7)]
    m.loft([(y, max(r, 0.02), c + Vector((0, y, 0))) for y, r in dome], sides, "paint")
    mast(m, c, level)
    return m


def mast(m, c, level):
    """The lattice mast: three legs braced in red and white bands from 30.6 m, two dishes, the aerial on top."""
    bands = 8
    for band in range(bands):
        y0, y1 = 30.6 + band * 2.6, 30.6 + (band + 1) * 2.6
        r0, r1 = 0.78 - band * 0.06, 0.72 - band * 0.06
        paint = "climbPaint" if band % 2 == 0 else "paint"
        if level == "near":
            legs = [(c + Vector((math.cos(a) * r0, y0, math.sin(a) * r0)), c + Vector((math.cos(a) * r1, y1, math.sin(a) * r1)))
                    for a in (k * TAU / 3 + 0.3 for k in range(3))]
            for k, (a, b) in enumerate(legs):
                m.tube(a, b, 0.12, paint, sides=6, caps=False)
                na, nb = legs[(k + 1) % 3]
                m.beam(a, nb, 0.07, paint)
                m.beam(a.lerp(b, 0.5), na.lerp(nb, 0.5), 0.07, paint)
        else:
            m.loft([(y0, r0, c + Vector((0, y0, 0))), (y1, r1, c + Vector((0, y1, 0)))], 6 if level == "mid" else 3, paint, caps=False)
    for y, turn in ((34.0, 0.4), (38.5, 2.6)):
        d = Vector((math.cos(turn), 0, math.sin(turn)))
        centre = c + Vector((0, y, 0)) + d * 1.0
        with m.at(Matrix.Translation(centre) @ Vector((0, 1, 0)).rotation_difference(d).to_matrix().to_4x4()):
            m.loft([(-0.05, 0.05, (0, -0.05, 0)), (0.25, 0.9, (0, 0.25, 0))], 12 if level == "near" else 6, "paint")
    m.tube(c + Vector((0, 51.4, 0)), c + Vector((0, 56.0, 0)), 0.08, "iron", sides=6)


CLIMBS = [
    ("buildings", "alpine_chapel", "climbFeature-0", "Alpine chapel", alpine_chapel),
    ("buildings", "chalet", "climbHouse-3", "Chalet", chalet),
    ("buildings", "weather_station", "summitTower-0", "Summit weather station", weather_station),
]
