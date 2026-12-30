# Houses for make_scenery.py: the village house frame the climbs' houses use, the narrow Dutch town houses of the
# terraces (gable-fronted or corniced, some over a shop with an awning and café tables) and the climbs' apartment
# blocks and pass hotels, each with the plain block under its roof the far tiles draw.
import math

from scenery_kit import Facade, Model, Piece, at, cuboid, facing, loft, tube, turn, v3

PLASTER, BRICK, STONE = "wall", "brick", "rock"


def tiled_roof(center, width, length, rise, thickness=0.16):
    """A pitched roof with thickness: slopes, an underside, boards along each edge and a ridge cap; ridge along z."""
    m = Model()
    c = v3(*center)
    w, l = width / 2 + 0.4, length / 2 + 0.4
    ridge, drop = c + v3(0, rise, 0), v3(0, -thickness, 0)
    for side in (-1, 1):
        ea, eb = c + v3(side * w, -0.15, -l), c + v3(side * w, -0.15, l)
        ra, rb = ridge + v3(0, 0, -l), ridge + v3(0, 0, l)
        n = v3(side * (rise + 0.15), w, 0).normalized()
        m.add("roof", facing([ea, eb, rb, ra], n))
        m.add("roof", facing([ea + drop, eb + drop, rb + drop, ra + drop], -n))
        m.add("roof", facing([ea, eb, eb + drop, ea + drop], (side, 0, 0)))
        for end in (-1, 1):
            a, b = (ea, ra) if end < 0 else (eb, rb)
            m.add("roof", facing([a, b, b + drop, a + drop], (0, 0, end)))
    m.add("roof", loft([ridge + v3(0, 0.02, -l), ridge + v3(0, 0.02, l)], [(0.14, 0.12), (0.14, 0.12)], 6))
    return m


def plain_roof(center, width, length, rise):
    """A far level's roof: two slopes, eaves overhanging."""
    m = Model()
    c = v3(*center)
    w, l = width / 2 + 0.35, length / 2 + 0.35
    for side in (-1, 1):
        n = v3(side * rise, w, 0)
        m.add("roof", facing([c + v3(side * w, -0.15, -l), c + v3(side * w, -0.15, l), c + v3(0, rise, l), c + v3(0, rise, -l)], n))
    return m


def roof_along_x(center, width, length, rise):
    return tiled_roof((0, 0, 0), width, length, rise), at(turn(math.pi / 2, (0, 1, 0)), center)


def add_roof_x(m, center, width, length, rise):
    roof, place = roof_along_x(center, width, length, rise)
    m.merge(roof, place)


def gable(z, width, base, rise):
    """The triangle of wall under the roof's end, facing ±z."""
    return facing([v3(-width / 2, base, z), v3(width / 2, base, z), v3(0, base + rise, z)], (0, 0, 1 if z > 0 else -1))


def _faces(face, quads, dims):
    """One piece from quads given as (along0, along1, y0, y1, out0, out1, normal) on `face`."""
    piece = Piece(dims=sorted(dims))
    for a0, a1, y0, y1, o0, o1, n in quads:
        corners = [face.point(a0, y0, o0), face.point(a1, y0, o1), face.point(a1, y1, o1), face.point(a0, y1, o0)]
        if a0 == a1:
            corners = [face.point(a0, y0, o0), face.point(a0, y0, o1), face.point(a0, y1, o1), face.point(a0, y1, o0)]
        elif y0 == y1:
            corners = [face.point(a0, y0, o0), face.point(a1, y0, o0), face.point(a1, y0, o1), face.point(a0, y0, o1)]
        part = facing(corners, n)
        base = len(piece.points)
        piece.points += part.points
        piece.tris += [(a + base, b + base, c + base) for a, b, c in part.tris]
    return piece


def lean_window(m, face, along, y, wide, tall, shutters):
    """Blocks of flats: the frame, a glazing bar and a sill with only their seen faces, so a hundred windows stay in budget."""
    bar, front, glass = 0.08, 0.08, 0.02
    r, n, up = face.right, face.normal, v3(0, 1, 0)
    a0, a1, y0, y1 = along - wide / 2, along + wide / 2, y - tall / 2, y + tall / 2
    m.add("glass", _faces(face, [(a0, a1, y0, y1, glass, glass, n)], (0, wide, tall)))
    for s in (-1, 1):
        edge = along + s * wide / 2
        m.add("wall", _faces(face, [(min(edge, edge + s * bar), max(edge, edge + s * bar), y0 - bar, y1 + bar, front, front, n),
                                    (edge, edge, y0, y1, glass, front, -s * r)], (0.06, bar, tall + bar * 2)))
        rail = y + s * tall / 2
        m.add("wall", _faces(face, [(a0, a1, min(rail, rail + s * bar), max(rail, rail + s * bar), front, front, n),
                                    (a0, a1, rail, rail, glass, front, -s * up)], (0.06, bar, wide)))
    m.add("wall", _faces(face, [(along - 0.0225, along + 0.0225, y0, y1, 0.07, 0.07, n),
                                (along - 0.0225, along - 0.0225, y0, y1, glass, 0.07, -r),
                                (along + 0.0225, along + 0.0225, y0, y1, glass, 0.07, r)], (0.045, 0.05, tall)))
    cross = y + tall * 0.18
    m.add("wall", _faces(face, [(a0, a1, cross - 0.0225, cross + 0.0225, 0.07, 0.07, n),
                                (a0, a1, cross + 0.0225, cross + 0.0225, glass, 0.07, up),
                                (a0, a1, cross - 0.0225, cross - 0.0225, glass, 0.07, -up)], (0.045, 0.05, wide)))
    sy, sw = y0 - bar - 0.04, wide + 0.34
    m.add("rock", _faces(face, [(along - sw / 2, along + sw / 2, sy - 0.04, sy + 0.04, 0.21, 0.21, n),
                                (along - sw / 2, along + sw / 2, sy + 0.04, sy + 0.04, 0, 0.21, up)], (0.08, 0.21, sw)))
    for s in (-1, 1) if shutters else ():
        m.add("iron", face.cuboid(along + s * (wide * 0.75 + bar + 0.04), y, wide / 2, tall + 0.1, 0.05, 0.03))


def window(m, face, along, y, wide, tall, shutters=False, simple=False):
    if simple:
        return lean_window(m, face, along, y, wide, tall, shutters)
    bar = 0.08
    m.add("glass", face.cuboid(along, y, wide, tall, 0.06, -0.01))
    for s in (-1, 1):
        m.add("wall", face.cuboid(along + s * (wide + bar) / 2, y, bar, tall + bar * 2, 0.16, 0))
        m.add("wall", face.cuboid(along, y + s * (tall + bar) / 2, wide, bar, 0.16, 0))
    m.add("wall", face.cuboid(along, y, 0.045, tall, 0.1, 0))
    m.add("wall", face.cuboid(along, y + tall * 0.18, wide, 0.045, 0.1, 0))
    m.add("rock", face.cuboid(along, y - tall / 2 - bar - 0.04, wide + 0.34, 0.08, 0.3, 0.06))
    if shutters:
        for s in (-1, 1):
            m.add("iron", face.cuboid(along + s * (wide * 0.75 + bar + 0.04), y, wide / 2, tall + 0.1, 0.05, 0.03))


def door(m, face, along):
    wide, tall = 1.0, 2.15
    m.add("roof", face.cuboid(along, tall / 2 + 0.3, wide, tall, 0.08, 0))
    m.add("glass", face.cuboid(along, tall + 0.55, wide, 0.4, 0.06, -0.01))
    for s in (-1, 1):
        m.add("wall", face.cuboid(along + s * (wide + 0.1) / 2, tall / 2 + 0.55, 0.1, tall + 0.7, 0.18, 0))
    m.add("wall", face.cuboid(along, tall + 0.8, wide + 0.2, 0.1, 0.18, 0))
    m.add("wall", face.cuboid(along, tall + 0.3, wide, 0.07, 0.14, 0))
    m.add("rock", face.cuboid(along, 0.15, wide + 0.5, 0.3, 0.9, 0.3))


def house(width, length, height, pitch=0.45, shutters=False, finish=PLASTER):
    """A village house (the climbs' stone, plaster and brick houses): walls on a stone plinth, gables, a tiled roof, a
    chimney, windows in bays along the long sides (±x) and a door in the middle bay. Ridge along z."""
    m = Model()
    w, l, h = width, length, height
    rise = w * pitch
    m.add(finish, cuboid((0, h / 2 - 0.5, 0), (w, h + 1, l)))
    m.add("rock", cuboid((0, -0.3, 0), (w + 0.08, 1.4, l + 0.08)))
    m.merge(tiled_roof((0, h, 0), w, l, rise))
    for end in (-1, 1):
        m.add(finish, gable(end * l / 2, w, h, rise - 0.14))
    m.add(finish, cuboid((w * 0.2, h + rise * 0.9, l * 0.28), (0.75, rise * 1.1, 0.75)))
    m.add("iron", cuboid((w * 0.2, h + rise * 1.46, l * 0.28), (0.9, 0.08, 0.9)))
    rows = [1.55, 4.15, 6.75] if h > 7.2 else [1.55, 4.15] if h > 4.6 else [1.55]
    for side in (-1, 1):
        face = Facade((side * w / 2, 0, 0), (side, 0, 0), (0, 0, -side))
        bays = max(2, int((l - 1.2) / 2.3))
        for bay in range(bays):
            along = (bay + 0.5) / bays * l - l / 2
            for row, y in enumerate(rows):
                if row == 0 and bay == bays // 2:
                    door(m, face, along)
                else:
                    window(m, face, along, y, 1.05, 1.35 if row == 0 else 1.15, shutters)
        end = Facade((0, 0, side * l / 2), (0, 0, side), (side, 0, 0))
        for row, y in enumerate(rows):
            for along in (-w * 0.24, w * 0.24):
                window(m, end, along, y, 0.95, 1.3 if row == 0 else 1.1, shutters)
        window(m, end, 0, h + rise * 0.38, 0.7, 0.8)
    return m


def far_block(width, length, height, rise):
    """A house far off: its walls as a block under two slopes."""
    m = Model()
    m.add("wall", cuboid((0, height / 2 - 0.5, 0), (width, height + 1, length)))
    m.merge(plain_roof((0, height, 0), width, length, rise))
    return m


# The town houses: frontage, storeys, gable, front and what's on the street. Front faces +x, frontage along z.
TOWN_HOUSES = [
    dict(frontage=5.2, storeys=3, gable="stepped", front=BRICK),
    dict(frontage=6.0, storeys=2, gable="neck", front=PLASTER, shop=True, awning=1, cafe=True),
    dict(frontage=4.8, storeys=3, gable="neck", front=BRICK, balcony=True),
    dict(frontage=6.6, storeys=2, gable="cornice", front=PLASTER, shop=True, awning=2),
    dict(frontage=5.6, storeys=2, gable="pitched", front=BRICK),
    dict(frontage=7.0, storeys=3, gable="cornice", front=STONE, shop=True, balcony=True),
    dict(frontage=5.0, storeys=2, gable="stepped", front=PLASTER, shop=True, awning=2, cafe=True),
    dict(frontage=6.2, storeys=3, gable="pitched", front=PLASTER, balcony=True),
    dict(frontage=5.4, storeys=2, gable="neck", front=STONE),
    dict(frontage=6.4, storeys=3, gable="stepped", front=BRICK, shop=True, awning=1),
]
STOREY, PLINTH, DEPTH = 2.9, 0.5, 10.0


def town_house(frontage, storeys, gable, front, shop=False, awning=0, balcony=False, cafe=False):
    m = Model()
    f, d = frontage, DEPTH
    h, x = PLINTH + storeys * STOREY, d / 2
    m.add(front, cuboid((0, h / 2 - 0.5, 0), (d, h + 1, f)))
    m.add("rock", cuboid((x - 0.2, PLINTH / 2 - 0.4, 0), (0.5, PLINTH + 0.8, f + 0.02)))
    town_gable(m, f, h, gable, front)
    face = Facade((x, 0, 0), (1, 0, 0), (0, 0, -1))
    bays = 3 if f > 5.8 else 2
    along = [(b + 0.5) / bays * f - f / 2 for b in range(bays)]
    for row in range(1, storeys):
        for a in along:
            window(m, face, a, PLINTH + row * STOREY + 1.35, 0.95, 1.55)
    if balcony:
        town_balcony(m, face, PLINTH + STOREY, f - 0.8)
    if shop:
        shopfront(m, face, f, awning)
    else:
        door(m, face, along[0])
        for a in along[1:]:
            window(m, face, a, PLINTH + 1.3, 0.95, 1.45)
    if cafe:
        cafe_tables(m, x + 1.4, f)
    return m


def far_town_house(frontage, storeys, **_):
    m = Model()
    h = PLINTH + storeys * STOREY
    m.add("wall", cuboid((0, h / 2 - 0.5, 0), (DEPTH, h + 1, frontage)))
    roof, place = plain_roof((0, 0, 0), frontage, DEPTH, frontage * 0.6), at(turn(math.pi / 2, (0, 1, 0)), (0, h, 0))
    m.merge(roof, place)
    return m


def town_gable(m, f, h, kind, front):
    """The roof and the front wall above the eaves that gives the street its skyline."""
    x = DEPTH / 2
    if kind == "cornice":
        m.merge(tiled_roof((-0.6, h, 0), DEPTH - 1.4, f - 0.2, 1.6))
        m.add(front, cuboid((x - 0.15, h + 0.45, 0), (0.3, 0.9, f)))
        m.add("wall", cuboid((x + 0.05, h + 0.95, 0), (0.5, 0.18, f + 0.2)))
        return
    rise = f * (0.55 if kind == "pitched" else 0.95)
    add_roof_x(m, (-0.25, h, 0), f - 0.3, DEPTH - 0.4, rise)
    if kind == "stepped":
        steps = 4
        for k in range(steps):
            width, tall = f * (1 - k / steps * 0.85), rise / steps
            m.add(front, cuboid((x - 0.2, h + tall * (k + 0.5), 0), (0.4, tall, width)))
            m.add("rock", cuboid((x - 0.15, h + tall * (k + 1) + 0.06, 0), (0.55, 0.12, width + 0.1)))
    elif kind == "neck":
        m.add(front, cuboid((x - 0.2, h + rise * 0.18, 0), (0.4, rise * 0.36, f)))
        m.add(front, cuboid((x - 0.2, h + rise * 0.62, 0), (0.4, rise * 0.56, f * 0.46)))
        m.add("wall", cuboid((x - 0.12, h + rise * 0.36 + 0.06, 0), (0.5, 0.12, f + 0.1)))
        m.add("wall", cuboid((x - 0.12, h + rise * 0.9 + 0.08, 0), (0.55, 0.16, f * 0.52)))
        for s in (-1, 1):
            m.add("wall", cuboid((x - 0.12, h + rise * 0.47, s * f * 0.31), (0.45, rise * 0.2, f * 0.16)))
    else:
        m.add(front, facing([v3(x, h, f / 2), v3(x, h, -f / 2), v3(x, h + rise - 0.1, 0)], (1, 0, 0)))
    # A hoist beam and a small attic window, as on the old merchants' houses.
    window(m, Facade((x, 0, 0), (1, 0, 0), (0, 0, -1)), 0, h + rise * 0.34, 0.7, 0.9)
    if kind != "pitched":
        m.add("timber", cuboid((x + 0.5, h + rise * 0.78, 0), (1.1, 0.16, 0.16)))


def shopfront(m, face, f, awning):
    glass = f - 2
    # Faces 2 cm apart, plinth (5 cm out), iron panel, glass: flush faces z-fight as the camera moves.
    m.add("glass", face.cuboid(-0.6, 1.55, glass, 2.3, 0.06, 0.06))
    m.add("iron", face.cuboid(-0.6, 1.55, glass + 0.24, 2.5, 0.1, 0.02))
    m.add("roof", face.cuboid(f / 2 - 0.85, 1.15, 0.95, 2.2, 0.08, 0.03))
    m.add("iron", face.cuboid(0, 3.05, f - 0.2, 0.5, 0.14, 0.04))
    if awning <= 0:
        return
    # Stripes down a canvas sloping out over the pavement.
    stripes, slope, reach = int(f / 0.5), 0.42, 1.7
    tilt = turn(-slope, (0, 0, 1))
    for k in range(stripes):
        z = (k + 0.5) / stripes * (f - 0.3) - (f - 0.3) / 2
        piece = cuboid((0, 0, 0), (reach, 0.04, (f - 0.3) / stripes)).moved(
            at(tilt, face.origin + v3(reach / 2 * math.cos(slope), 2.95 - reach / 2 * math.sin(slope), z)))
        m.add("paint" if k % 2 == 0 else "climbPaint" if awning == 1 else "sprintPaint", piece)


def town_balcony(m, face, y, width):
    m.add("rock", face.cuboid(0, y + 0.05, width, 0.16, 0.9, 0.45))
    m.add("iron", face.cuboid(0, y + 1.05, width, 0.06, 0.06, 0.88))
    for k in range(int(width / 0.25) + 1):
        m.add("iron", face.cuboid(k * 0.25 - width / 2, y + 0.6, 0.03, 0.9, 0.03, 0.88))
    for s in (-1, 1):
        m.add("iron", face.cuboid(s * width / 2, y + 0.6, 0.05, 0.9, 0.85, 0.45))


def cafe_tables(m, x, frontage):
    """Two tables with chairs under a parasol on the pavement in front."""
    for z in (-frontage * 0.22, frontage * 0.24):
        base = v3(x, 0, z)
        m.add("iron", tube(base, base + v3(0, 0.72, 0), 0.04, 6))
        m.add("paint", loft([base + v3(0, 0.72, 0), base + v3(0, 0.76, 0)], [0.36, 0.36], 10))
        for s in (-1, 1):
            seat = base + v3(0, 0, s * 0.62)
            m.add("iron", cuboid(seat + v3(0, 0.45, 0), (0.42, 0.05, 0.42)))
            m.add("iron", cuboid(seat + v3(0, 0.22, 0), (0.05, 0.45, 0.05)))
            m.add("iron", cuboid(seat + v3(0, 0.7, s * 0.2), (0.42, 0.5, 0.04)))
        m.add("iron", tube(base + v3(0, 0.76, 0), base + v3(0, 2.3, 0), 0.025, 5))
        m.add("climbPaint", loft([base + v3(0, 2.05, 0), base + v3(0, 2.3, 0), base + v3(0, 2.45, 0)], [1.2, 0.7, 0.05], 8))


# The climbs' houses: half-width across the road, eaves height, half-length along it, and roof pitch.
CLIMB_SIZES = {
    "stone_house": ((3.5, 6.0, 5.0), 0.32), "tall_stone_house": ((3.0, 8.6, 6.0), 0.32),
    "plaster_house": ((3.75, 5.8, 4.5), 0.32), "apartments": ((7.0, 17.0, 16.0), 0.3),
    "pass_hotel": ((6.0, 11.5, 11.0), 0.36), "farmhouse": ((3.5, 3.2, 9.0), 0.85), "barn": ((5.0, 4.5, 8.0), 0.9),
}


def climb_house(name, bands=False):
    (x, y, z), pitch = CLIMB_SIZES[name]
    if name == "apartments":
        return flats((x, y, z), 6, False, bands)
    if name == "pass_hotel":
        return flats((x, y, z), 4, True, bands)
    finish = {"plaster_house": PLASTER, "farmhouse": BRICK, "barn": BRICK}.get(name, STONE)
    return house(x * 2, z * 2, y, pitch, shutters=finish != BRICK, finish=finish)


def far_climb_house(name):
    (x, y, z), pitch = CLIMB_SIZES[name]
    return far_block(x * 2, z * 2, y, x * 2 * pitch)


# The blocks' mid levels draw each storey's windows as one band of glass.
CLIMB_MIDS = {name: {"mid": lambda n=name: climb_house(n, bands=True)} for name in ("apartments", "pass_hotel")}


def flats(size, storeys, stone_base, bands=False):
    """A block of `storeys`: a window in every bay of its long sides (or one band of glass per storey from further
    off), timber balconies along each upper storey."""
    m = Model()
    w, l, h = size[0] * 2, size[2] * 2, size[1]
    storey = h / storeys
    m.add("wall", cuboid((0, h / 2 - 0.5, 0), (w, h + 1, l)))
    if stone_base:
        m.add("rock", cuboid((0, storey / 2 - 0.4, 0), (w + 0.1, storey + 0.8, l + 0.1)))
    rise = w * 0.3
    m.merge(tiled_roof((0, h, 0), w + 0.6, l + 0.6, rise))
    for end in (-1, 1):
        m.add("wall", gable(end * l / 2, w, h, rise - 0.14))
    bays = int(l / 3.2)
    for side in (-1, 1):
        face = Facade((side * w / 2, 0, 0), (side, 0, 0), (0, 0, -side))
        for floor in range(storeys if bands else 0):
            # Clear of the stone base's face, 5 cm out, so the ground floor's band doesn't z-fight with it.
            m.add("glass", face.cuboid(0, floor * storey + storey * 0.48, l - 2, 1.5, 0.06, 0.04))
        for bay in range(0 if bands else bays):
            along = (bay + 0.5) / bays * l - l / 2
            for floor in range(storeys):
                if floor == 0 and side > 0 and bay == bays // 2:
                    door(m, face, along)
                    continue
                window(m, face, along, floor * storey + storey * 0.48, 1.4, 1.5, stone_base, simple=True)
        for floor in range(1, storeys):
            bx, by, depth = side * w / 2, floor * storey - 0.1, 1.2
            outer = bx + side * depth
            m.add("timber", cuboid((bx + side * depth / 2, by, 0), (depth, 0.16, l - 1)))
            m.add("timber", cuboid((outer, by + 1.0, 0), (0.08, 0.1, l - 1)))
            m.add("timber", cuboid((outer, by + 0.5, 0), (0.04, 0.8, l - 1.1)))
    return m
