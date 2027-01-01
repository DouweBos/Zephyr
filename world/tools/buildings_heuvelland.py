# Heuvelland's houses for make_buildings.py (South Limburg, spec aeolia-world-design.md's Heuvelland): the two-storey
# vakwerk house, the long vakwerk cottage with its barn end, and the marl cottage with brick quoins. House frame: the
# ridge along z, the street front at +x; ground at y = 0, the plinth reaching a metre below for the slope.
import math

from buildings_kit import Model
from buildings_parts import chimney, facade_frame, gabled_block
from heuvelland_kit import dark_roof, door, facade, plinth, quoins, surround, vakwerk, window

PITCH = math.radians(50)


def sides(w, l):
    """The four facades: front (+x), back (-x), and the gable ends (+z, -z)."""
    return (facade((w / 2, 0, 0), (1, 0, 0), (0, 0, -1)), facade((-w / 2, 0, 0), (-1, 0, 0), (0, 0, 1)),
            facade((0, 0, l / 2), (0, 0, 1), (1, 0, 0)), facade((0, 0, -l / 2), (0, 0, -1), (-1, 0, 0)))


def vakwerk_house(level):
    """A two-storey Limburg vakwerk house: tarred oak posts, rails and corner braces over limewashed panels, on a
    blue-stone plinth; small-paned windows between the posts, the front door under its rail, a steep anthracite roof."""
    m = Model()
    w, l, eave = 7.0, 10.0, 5.7
    rise = w / 2 * math.tan(PITCH)
    storeys = [(0.6, 3.2), (3.2, eave)]
    gabled_block(m, w, l, eave, rise - 0.14, "trim")
    front, back, north, south = sides(w, l)
    low, high = 2.11, 4.65
    plan = {(0, 1): "window", (0, 2): "window", (0, 4): "door", (0, 6): "window",
            (1, 1): "window", (1, 2): "window", (1, 4): "window", (1, 5): "window", (1, 6): "window"}
    vakwerk(m, front, l, storeys, level, plan,
            windows=[(s, b, low if s == 0 else high, 0.78, 0.9) for (s, b), k in plan.items() if k == "window"],
            doors=[("door", 4, 1, 0.6, 2.0)])
    plan = {(0, 1): "window", (0, 4): "door", (0, 6): "window", (1, 1): "window", (1, 6): "window"}
    vakwerk(m, back, l, storeys, level, plan,
            windows=[(s, b, low if s == 0 else high, 0.78, 0.9) for (s, b), k in plan.items() if k == "window"],
            doors=[("door", 4, 1, 0.6, 2.0)])
    for end in (north, south):
        plan = {(0, 1): "window", (0, 4): "window", (1, 1): "window", (1, 4): "window"}
        vakwerk(m, end, w, storeys, level, plan, gable=rise,
                windows=[(s, b, low if s == 0 else high, 0.78, 0.9) for (s, b), k in plan.items() if k == "window"])
    plinth(m, w, l, 0.6)
    dark_roof(m, (0, eave, 0), w, l, rise, level)
    chimney(m, 0.0, -l * 0.28, eave + rise * 0.5, eave + rise + 0.8, level, "brick")
    return m


def vakwerk_cottage(level):
    """A long low vakwerk farm cottage, house and barn under one roof (the Epen long-house): the house end with its
    door and windows, the barn end with wide plank doors and a boarded gable; a dark tiled roof, brick chimney."""
    m = Model()
    w, l, eave = 6.5, 12.0, 3.6
    rise = w / 2 * math.tan(PITCH)
    storeys = [(0.5, eave)]
    gabled_block(m, w, l, eave, rise - 0.14, "trim")
    front, back, north, south = sides(w, l)
    # Front bays 0-9 run from +z to -z: the house at +z, the barn from bay 6.
    plan = {(0, 1): "window", (0, 2): "door", (0, 4): "window", (0, 6): "barn", (0, 7): "barn", (0, 8): "barn"}
    vakwerk(m, front, l, storeys, level, plan, windows=[(0, 1, 2.2, 0.78, 0.95), (0, 4, 2.2, 0.78, 0.95)],
            doors=[("door", 2, 1, 0.5, 2.0), ("barn", 6, 3, 0.05, 3.1)])
    plan = {(0, 7): "door", (0, 1): "window", (0, 4): "window"}
    vakwerk(m, back, l, storeys, level, plan, windows=[(0, 1, 2.2, 0.7, 0.8), (0, 4, 2.2, 0.6, 0.55)],
            doors=[("door", 7, 1, 0.5, 2.0)])
    vakwerk(m, north, w, storeys, level, {(0, 1): "window", (0, 3): "window"}, gable=rise,
            windows=[(0, 1, 2.2, 0.78, 0.95), (0, 3, 2.2, 0.78, 0.95)])
    vakwerk(m, south, w, storeys, level, {}, gable=rise, boarded=True)
    posts = [-l / 2 + 0.1 + k * (l - 0.2) / 10 for k in range(11)]
    plinth(m, w, l, 0.5, gaps={"+x": [(posts[6] + 0.1, posts[9] - 0.1)]})
    dark_roof(m, (0, eave, 0), w, l, rise, level, overhang=0.4)
    chimney(m, 0.0, l * 0.18, eave + rise * 0.5, eave + rise + 0.7, level, "brick")
    return m


def marl_house(level):
    """A marl cottage: cream mergel walls on a blue-stone plinth, red-brick quoins, window surrounds with keystones and
    a band between the floors, green shutters, a red tiled roof with chimneys at both gables."""
    m = Model()
    w, l, eave = 6.0, 9.0, 4.4
    rise = w / 2 * math.tan(math.radians(47))
    gabled_block(m, w, l, eave, rise - 0.14, "marl")
    front, back, north, south = sides(w, l)
    low, high = 1.65, 3.7
    for along in (-3.05, -1.45, 1.45, 3.05):
        surround(m, front, along, low, 0.8, 1.05, level, keystone="marl")
        window(m, front, along, low, 0.8, 1.05, level, reveal="marl", panes=(2, 3), shutters=True, sill="rock")
    door(m, front, 0, 0.5, 1.0, 2.1, level, frame="brick", arched=False)
    surround(m, front, 0, 0.5 + 1.05, 1.0, 2.1, level, keystone="marl")
    for along in (-2.3, 0.0, 2.3):
        surround(m, front, along, high, 0.6, 0.55, level)
        window(m, front, along, high, 0.6, 0.55, level, reveal="marl", panes=(2, 2))
    for along in (-2.4, 2.4):
        surround(m, back, along, low, 0.75, 0.9, level)
        window(m, back, along, low, 0.75, 0.9, level, reveal="marl", panes=(2, 2), sill="rock")
    door(m, back, 0, 0.5, 0.95, 2.0, level, frame="brick")
    for end in (north, south):
        for along in (-1.4, 1.4):
            surround(m, end, along, low, 0.75, 0.95, level)
            window(m, end, along, low, 0.75, 0.95, level, reveal="marl", panes=(2, 3), sill="rock")
        surround(m, end, 0, eave + rise * 0.3, 0.55, 0.6, level)
        window(m, end, 0, eave + rise * 0.3, 0.55, 0.6, level, reveal="marl", panes=(2, 2))
    # The brick band between the floors: the upper windows sit above it.
    for face, run in ((front, l), (back, l), (north, w), (south, w)):
        with m.at(facade_frame(face)):
            m.box((0, 2.86, 0.015), (run, 0.24, 0.05), "brick", skip=("-z",) if level == "near" else ("-z", "+x", "-x", "+y", "-y"))
    for sx in (-1, 1):
        for sz in (-1, 1):
            quoins(m, sx * w / 2, sz * l / 2, sx, sz, 0.5, eave, level)
    plinth(m, w, l, 0.5)
    dark_roof(m, (0, eave, 0), w, l, rise, level, overhang=0.3, mat="roof")
    for sz in (-1, 1):
        chimney(m, 0.0, sz * (l / 2 - 0.5), eave + rise * 0.6, eave + rise + 0.7, level, "brick")
    return m



HOUSES = [
    ("buildings", "vakwerk_house", "house-16", "Vakwerk house", vakwerk_house),
    ("buildings", "vakwerk_cottage", "house-17", "Vakwerk cottage", vakwerk_cottage),
    ("buildings", "marl_house", "house-18", "Marl house", marl_house),
]
