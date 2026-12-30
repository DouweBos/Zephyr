# The road pieces' fixed parts for make_scenery.py (spec island-level.md, Pieces): a kerb's sloped end stone where a
# threshold's kerb begins, a town gateway's posts, a bollard, and the town's name sign. Signs face -x; kerbs run along +x.
from scenery_kit import Model, at, cuboid, loft, turn, v3


def kerb_stone():
    """A metre of concrete kerb rising from the road to its 12 cm, then a full block: where a kerb begins."""
    m = Model()
    m.add("wall", cuboid((0, -0.1, 0), (1.0, 0.24, 0.18)), at(turn(0.12, (0, 0, 1)), (-0.5, 0.0, 0)))
    m.add("wall", cuboid((0.5, 0.0, 0), (1.0, 0.24, 0.18)))
    return m


def gateway_post():
    """A town gateway's post: white with two red bands and a reflector, 1.2 m on a concrete foot."""
    m = Model()
    m.add("wall", cuboid((0, -0.1, 0), (0.4, 0.3, 0.4)))
    m.add("paint", loft([v3(0, 0.05, 0), v3(0, 1.2, 0)], [0.11, 0.1], 10))
    for y in (0.55, 0.85):
        m.add("climbPaint", loft([v3(0, y, 0), v3(0, y + 0.14, 0)], [0.112, 0.112], 10))
    m.add("lamp", cuboid((-0.1, 1.05, 0), (0.02, 0.08, 0.06)))
    return m


def bollard():
    """A dark iron bollard, 0.9 m, flared at its foot and capped."""
    m = Model()
    m.add("iron", loft([v3(0, -0.2, 0), v3(0, 0.05, 0), v3(0, 0.8, 0), v3(0, 0.9, 0)], [0.1, 0.085, 0.07, 0.05], 10))
    m.add("paint", loft([v3(0, 0.7, 0), v3(0, 0.76, 0)], [0.073, 0.073], 10))
    return m


def name_sign():
    """A town's name sign: a blue plate in a white border on two posts, its face read from -x."""
    m = Model()
    width, height, y = 1.6, 0.6, 1.9
    for z in (-width * 0.4, width * 0.4):
        m.add("iron", loft([v3(0.04, -0.3, z), v3(0.04, y + height / 2, z)], [0.04, 0.04], 6))
    m.add("paint", cuboid((0, y, 0), (0.04, height, width)))
    m.add("signBlue", cuboid((-0.005, y, 0), (0.04, height - 0.08, width - 0.08)))
    for k in range(5):
        m.add("paint", cuboid((-0.03, y, -0.5 + k * 0.25), (0.01, 0.18, 0.14)))
    return m


MODELS = [
    ("props", "kerb_stone", "kerbStone-0", "Kerb end stone", kerb_stone),
    ("props", "gateway_post", "gatewayPost-0", "Town gateway post", gateway_post),
    ("props", "bollard", "bollard-0", "Bollard", bollard),
    ("props", "name_sign", "nameSign-0", "Town name sign", name_sign),
]
