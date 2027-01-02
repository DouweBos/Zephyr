# A small Dutch lock (schutsluis) for make_scenery.py, built to scale by `place::river_works` from the design's chamber:
# 5 m modules of chamber wall (brick face under a bluestone coping, plain, with a bollard or with a ladder) and one
# timber mitre-gate leaf with its balance beam, which the world stretches across to each chamber's width.
from scenery_kit import Model, cuboid, loft, tube, v3

# A module's length along the wall, how far its brick face runs below the coping, and how deep it reaches in all.
MODULE = 5.0
BRICK = 5.6
DEPTH = 9.0
# A gate leaf's width as modelled (the world scales it across), and how deep it reaches below the coping.
LEAF = 4.0
LEAF_DEPTH = 8.0


def lock_wall(variant):
    """5 m of chamber wall facing +x, coping top at y = 0: a brick face with a bluestone coping and a white edge, the
    fill behind it, concrete below the brick; plain, with an iron bollard on the coping, or with a ladder in a recess."""
    m = Model()
    # The coping: bluestone slabs, a little proud of the face, with the white-painted edge locks carry for the boats.
    m.add("rock", cuboid((-0.3, -0.18, 0), (0.7, 0.36, MODULE + 0.01)))
    m.add("paint", cuboid((0.03, -0.1, 0), (0.04, 0.16, MODULE + 0.01)))
    # The brick face, set back a hair under the coping, in courses of five metres' length.
    m.add("brick", cuboid((-0.6, -0.36 - BRICK / 2, 0), (1.2, BRICK, MODULE)))
    # Concrete foot down into the bed, and the wall's body behind the face.
    m.add("rock", cuboid((-0.7, -0.36 - BRICK - (DEPTH - BRICK) / 2, 0), (1.4, DEPTH - BRICK, MODULE)))
    m.add("rock", cuboid((-1.85, -DEPTH / 2, 0), (1.3, DEPTH - 0.4, MODULE)))
    # A fendering timber along the face where boats rub, at the usual water's height.
    for y in (-1.6, -3.4):
        m.add("timber", cuboid((0.08, y, 0), (0.16, 0.22, MODULE - 0.2)))
    if variant == 1:
        # A cast-iron bollard: a waisted post with a cap, set back from the edge.
        m.add("iron", loft([v3(-0.35, y, 0) for y in (0.0, 0.18, 0.5, 0.58, 0.66)], [0.2, 0.15, 0.13, 0.19, 0.17], 12))
    elif variant == 2:
        # A ladder down into the chamber in a recess of the face, its stiles curling over the coping.
        m.add("rock", cuboid((-0.02, -3.5, 0), (0.06, 6.4, 0.9)))
        for s in (-1, 1):
            m.add("iron", cuboid((0.1, -3.2, s * 0.24), (0.05, 6.6, 0.05)))
            m.add("iron", tube((0.1, 0.0, s * 0.24), (-0.25, 0.55, s * 0.24), 0.03, 6))
        for k in range(20):
            m.add("iron", cuboid((0.1, -6.3 + k * 0.32, 0), (0.04, 0.035, 0.5)))
    return m


def lock_gate():
    """One leaf of a mitre gate, hinged at the origin and reaching LEAF m along +x, top at the coping (y = 0): a timber
    leaf of heel and mitre posts, rails and planking, a walkway with a white rail on top, the paddle gear's iron rack,
    and the white balance beam reaching back over the wall along -x."""
    m = Model()
    m.add("timber", cuboid((LEAF / 2, -LEAF_DEPTH / 2, 0), (LEAF, LEAF_DEPTH, 0.3)))
    for x in (0.15, LEAF - 0.15):
        m.add("timber", cuboid((x, -LEAF_DEPTH / 2 + 0.05, 0), (0.34, LEAF_DEPTH + 0.1, 0.42)))
    for y in (-0.25, -1.4, -2.6, -3.8, -5.0):
        m.add("timber", cuboid((LEAF / 2, y, -0.2), (LEAF - 0.3, 0.26, 0.14)))
    # Walkway on top, a handrail on its downstream side.
    m.add("timber", cuboid((LEAF / 2, 0.06, 0.28), (LEAF, 0.08, 0.7)))
    for x in (0.2, LEAF / 2, LEAF - 0.2):
        m.add("paint", cuboid((x, 0.55, 0.6), (0.05, 0.9, 0.05)))
    m.add("paint", cuboid((LEAF / 2, 1.0, 0.6), (LEAF, 0.05, 0.05)))
    m.add("paint", cuboid((LEAF / 2, 0.55, 0.6), (LEAF, 0.04, 0.04)))
    # The paddle gear: an iron rack and winding head on the leaf, over the paddle hole.
    m.add("iron", cuboid((LEAF * 0.6, 0.45, -0.1), (0.2, 0.9, 0.2)))
    m.add("iron", cuboid((LEAF * 0.6, 0.95, -0.1), (0.36, 0.14, 0.3)))
    # The balance beam: a heavy timber painted white, black at its end, from over the mitre post back past the heel.
    m.add("paint", cuboid((-1.6, 0.75, -0.05), (5.2, 0.4, 0.4)))
    m.add("iron", cuboid((-4.35, 0.75, -0.05), (0.3, 0.42, 0.42)))
    m.add("timber", cuboid((0.15, 0.4, -0.05), (0.3, 0.5, 0.3)))
    return m


MODELS = [
    ("props", "lock_wall_plain", "lockWall-0", "Lock wall, plain", lambda: lock_wall(0)),
    ("props", "lock_wall_bollard", "lockWall-1", "Lock wall, bollard", lambda: lock_wall(1)),
    ("props", "lock_wall_ladder", "lockWall-2", "Lock wall, ladder", lambda: lock_wall(2)),
    ("props", "lock_gate", "lockGate-0", "Lock gate", lock_gate),
]
