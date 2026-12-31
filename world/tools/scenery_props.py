# Road furniture and signs for make_scenery.py: kilometre stones, hairpin plates and the glyphs their numbers are set
# in, segment boards and lines, the climbs' café terrace and pass sign, quays, parapets, barriers, guard rails, chevron boards, snow poles, the
# boardwalk's rail, dry-stone walls, the bridges' blocks, and the harbours' props and light. Signs face -x; road furniture runs along +x.
import math

from scenery_kit import Model, at, cuboid, facing, loft, lumps, tube, turn, v3, ellipsoid

# Lit segments of each digit: top, top right, bottom right, bottom, bottom left, top left, middle.
SEGMENTS = {"0": [0, 1, 2, 3, 4, 5], "1": [1, 2], "2": [0, 1, 6, 4, 3], "3": [0, 1, 6, 2, 3], "4": [5, 6, 1, 2],
            "5": [0, 5, 6, 2, 3], "6": [0, 5, 6, 4, 2, 3], "7": [0, 1, 2], "8": [0, 1, 2, 3, 4, 5, 6], "9": [0, 1, 2, 3, 5, 6]}
BOARD_METRES = [1000, 500, 200, 100]
LINE_SPANS = [("road", 4.6), ("lane", 3.0), ("track", 2.2)]


def bars(w, h):
    """Bar centres (y, z) of a seven-segment digit `w` wide and `2h` tall, +z the reader's right."""
    return [(h, 0), (h / 2, w / 2), (-h / 2, w / 2), (-h, 0), (-h / 2, -w / 2), (h / 2, -w / 2), (0, 0)]


def seven_segment(m, digit, center, w, h, t, glyph=False):
    """A digit's bars on a face read from -x; a glyph's bars overlap at the corners."""
    lap = t if glyph else 0
    for i in SEGMENTS[digit]:
        y, z = bars(w, h)[i]
        size = (0.03, t, w + lap) if i in (0, 3, 6) else (0.03, h + lap, t)
        m.add("iron", cuboid(center + v3(0, y, z), size))


def glyph(index):
    """0 to 9 then "%", 1 m tall, just off the face at x = 0 and read from -x; centred on the file's origin."""
    m = Model()
    if index >= 10:
        m.add("iron", cuboid((-0.015, 0.3, -0.16), (0.03, 0.22, 0.2)))
        m.add("iron", cuboid((-0.015, -0.3, 0.16), (0.03, 0.22, 0.2)))
        m.add("iron", cuboid((0, 0, 0), (0.03, 1.0, 0.1)), at(turn(-0.62, (1, 0, 0)), (-0.015, 0, 0)))
        return m
    seven_segment(m, str(index), v3(-0.015, 0, 0), 0.5, 0.5, 0.12, glyph=True)
    return m


def kilometre_stone():
    """1.3 m of white slab on a stone plinth, a red cap rounded over its top."""
    m = Model()
    m.add("rock", cuboid((0, -0.15, 0), (0.42, 0.5, 0.86)))
    m.add("paint", cuboid((0, 0.65, 0), (0.28, 1.3, 0.7)))
    m.add("climbPaint", loft([v3(-0.15, 1.3, 0), v3(0.15, 1.3, 0)], [0.35, 0.35], 16))
    m.add("climbPaint", cuboid((0, 1.22, 0), (0.3, 0.16, 0.71)))
    m.add("iron", cuboid((-0.145, 0.72, 0), (0.01, 0.025, 0.5)))
    return m


def hairpin_plate():
    """A plate on two posts: white inside a red border, big enough to read from the chase camera."""
    m = Model()
    width, height, y, band = 1.7, 1.3, 2.1, 0.11
    for z in (-width * 0.38, width * 0.38):
        m.add("iron", tube((0.04, -0.3, z), (0.04, y + height / 2 + 0.05, z), 0.05, 6))
    m.add("paint", cuboid((0, y, 0), (0.04, height, width)))
    for dy in (-1, 1):
        m.add("climbPaint", cuboid((-0.005, y + dy * (height - band) / 2, 0), (0.05, band, width)))
    for dz in (-1, 1):
        m.add("climbPaint", cuboid((-0.005, y, dz * (width - band) / 2), (0.05, height, band)))
    return m


def segment_board(metres):
    """A white board on two posts facing the riders coming up to it, its metres in dark seven-segment digits."""
    m = Model()
    width, height, bottom = 1.9, 1.0, 1.1
    for z in (-width / 2 + 0.15, width / 2 - 0.15):
        m.add("iron", tube((0.05, -0.3, z), (0.05, bottom + height, z), 0.05, 6))
    m.add("paint", cuboid((0, bottom + height / 2, 0), (0.05, height, width)))
    digits = str(metres)
    for k, d in enumerate(digits):
        z = (k - (len(digits) - 1) / 2) * 0.46
        seven_segment(m, d, v3(-0.04, bottom + height / 2, z), 0.3, 0.3, 0.07)
    return m


def line(span, chequered):
    """A band across the road at a segment's start (white) or finish (chequered), just proud of the asphalt."""
    m = Model()
    y, depth = 0.05, 0.8 if chequered else 0.5
    if not chequered:
        m.add("paint", cuboid((0, y, 0), (depth, 0.03, span * 2)))
        return m
    squares = max(2, int(span * 2 / 0.4))
    side = span * 2 / squares
    for k in range(squares):
        for row in range(2):
            piece = cuboid((row * depth / 2 - depth / 4, y, (k + 0.5) * side - span), (depth / 2, 0.03, side))
            m.add("paint" if (k + row) % 2 == 0 else "iron", piece)
    return m


def cafe_terrace():
    """Four tables with their chairs under red and white parasols, on a paved deck, along x."""
    m = Model()
    m.add("rock", cuboid((0, -0.2, 0), (12, 0.5, 4.5)))
    for k in range(4):
        c = v3(k * 3 - 4.5, 0, 0)
        m.add("iron", tube(c, c + v3(0, 0.74, 0), 0.04, 6))
        m.add("paint", loft([c + v3(0, 0.74, 0), c + v3(0, 0.77, 0)], [0.4, 0.4], 12))
        a = 0.4
        while a < 2 * math.pi:
            p = c + v3(math.cos(a) * 0.75, 0, math.sin(a) * 0.75)
            m.add("iron", cuboid(p + v3(0, 0.23, 0), (0.42, 0.46, 0.42)))
            back = (0.06 + abs(math.sin(a)) * 0.36, 0.5, 0.06 + abs(math.cos(a)) * 0.36)
            m.add("iron", cuboid(p + v3(math.cos(a) * 0.19, 0.7, math.sin(a) * 0.19), back))
            a += math.pi / 2
        m.add("iron", tube(c + v3(0, 0.77, 0), c + v3(0, 2.5, 0), 0.03, 6))
        m.add("climbPaint" if k % 2 == 0 else "paint", loft([c + v3(0, 2.1, 0), c + v3(0, 2.55, 0)], [1.35, 0.05], 8))
    return m


def pass_sign():
    """A white panel on two posts, red-bordered, a white peak on a red disc beside the altitude (placed as glyphs)."""
    m = Model()
    for z in (-1.35, 1.35):
        m.add("iron", tube((0.06, -0.3, z), (0.06, 3.4, z), 0.06, 6))
    m.add("paint", cuboid((0, 2.5, 0), (0.05, 1.5, 3.2)))
    for y, z, size in ((3.22, 0, (0.06, 0.08, 3.2)), (1.78, 0, (0.06, 0.08, 3.2)), (2.5, -1.57, (0.06, 1.5, 0.08)), (2.5, 1.57, (0.06, 1.5, 0.08))):
        m.add("climbPaint", cuboid((-0.005, y, z), size))
    m.add("climbPaint", loft([v3(-0.03, 2.5, -1.0), v3(-0.05, 2.5, -1.0)], [0.42, 0.42], 18))
    m.add("paint", facing([v3(-0.06, 2.24, -1.32), v3(-0.06, 2.24, -0.68), v3(-0.06, 2.72, -0.98)], (-1, 0, 0)))
    return m


def quay(variant):
    """A 6.5 m length of harbour wall facing +x, its paving behind: plain, with a bollard or with a ladder."""
    m = Model()
    length, top = 6.5, 1.25
    m.add("rock", cuboid((-1.2, (top - 3.2) / 2, 0), (2.4, top + 3.2, length)))
    m.add("rock", cuboid((-0.3, top + 0.08, 0), (0.9, 0.16, length + 0.02)))
    m.add("rock", cuboid((-4.9, top + 0.02, 0), (8.6, 0.36, length + 0.02)))
    if variant == 1:
        m.add("iron", loft([v3(-0.55, top + y, 0) for y in (0.16, 0.55, 0.62, 0.7)], [0.16, 0.12, 0.2, 0.17], 10))
    elif variant == 2:
        for s in (-1, 1):
            m.add("iron", cuboid((0.1, top - 1.4, s * 0.25), (0.06, 3.4, 0.06)))
        for k in range(10):
            m.add("iron", cuboid((0.1, top - 2.9 + k * 0.32, 0), (0.05, 0.04, 0.5)))
    return m


def parapet(kind):
    """3 m of road edge: mortared stone, timber barrier, sea wall or knee-high dry stone."""
    m = Model()
    if kind == "stone":
        m.add("rock", cuboid((0, 0.2, 0), (3.08, 1.0, 0.45)))
        m.add("wall", cuboid((0, 0.74, 0), (3.12, 0.09, 0.55)))
    elif kind == "timber":
        m.add("timber", cuboid((-1.4, 0.2, 0), (0.16, 1.2, 0.16)))
        m.add("timber", loft([v3(-1.5, 0.68, 0), v3(1.5, 0.68, 0)], [0.11, 0.11], 6))
        m.add("timber", cuboid((0, 0.36, 0.02), (3.0, 0.18, 0.06)))
    elif kind == "sea":
        m.add("rock", cuboid((0, 0.05, 0), (3.0, 0.9, 0.5)))
        m.add("wall", cuboid((0, 0.55, 0), (3.02, 0.12, 0.58)))
    else:
        m.add("rock", cuboid((0, 0.05, 0), (3.08, 0.6, 0.5)))
        m.add("rock", cuboid((0, 0.4, 0), (3.12, 0.1, 0.56)))
    return m


def guard_rail():
    """3 m of galvanised W-beam on a post: a pressed face with two ridges catching the light, a dark spacer to the post."""
    m = Model()
    m.add("steel", cuboid((-1.45, 0.3, 0.14), (0.1, 0.9, 0.1)))
    m.add("iron", cuboid((-1.45, 0.6, 0.06), (0.08, 0.2, 0.08)))
    m.add("steel", cuboid((0, 0.6, 0), (3.02, 0.3, 0.03)))
    for y in (0.52, 0.68):
        m.add("steel", cuboid((0, y, -0.025), (3.02, 0.05, 0.04)))
    return m


def chevron_board(right):
    """A bend's chevron board on a post, white with two red chevrons pointing the way the road turns; faces -x."""
    m = Model()
    m.add("iron", tube((0.04, -0.3, 0), (0.04, 1.4, 0), 0.04, 6))
    m.add("paint", cuboid((0, 1.05, 0), (0.04, 0.75, 0.6)))
    side = 1 if right else -1
    for dz in (-0.12, 0.12):
        for up in (1, -1):
            # Each chevron is two bars meeting at its point, toward the reader's right (+z) for a right-hand bend.
            m.add("climbPaint", cuboid((0, 0, 0), (0.02, 0.36, 0.11)),
                  at(turn(-up * side * 0.62, (1, 0, 0)), (-0.03, 1.05 + up * 0.12, dz * side - side * 0.02)))
    return m


def snow_pole():
    """2.6 m of post banded red and white so ploughs find the road's edge."""
    m = Model()
    for band in range(6):
        m.add("paint" if band % 2 == 0 else "climbPaint", cuboid((0, band * 0.42 + 0.21, 0), (0.07, 0.42, 0.07)))
    return m


def railing():
    """One 5 m bay of the boardwalk's rail: posts in the marsh, a top rail and a mid rail; along +x."""
    m = Model()
    for x in (-2.5, 0.0):
        m.add("timber", cuboid((x, 0.05, 0), (0.14, 1.9, 0.14)))
    m.add("timber", cuboid((0, 1.0, 0), (5.0, 0.1, 0.08)))
    m.add("timber", cuboid((0, 0.55, 0), (5.0, 0.07, 0.05)))
    return m


def stone_wall():
    """9 m of low dry-stone wall: three courses of flat, uneven stones laid breaking joint."""
    m = Model()
    for course in range(3):
        x, k = -4.4 + (course % 2) * 0.24, 0
        while x < 4.4:
            seed = k * 7 + course * 31
            half = 0.22 + 0.1 * (math.sin(seed * 1.3) * 0.5 + 0.5) - course * 0.015
            y = course * 0.2 + 0.1 + math.sin(seed * 2.1) * 0.015
            radii = (half, 0.1 + 0.02 * math.sin(seed * 3.1), 0.24 - course * 0.03)
            m.add("rock", ellipsoid((x + half, y, math.sin(seed * 0.7) * 0.03), radii, 3, 4, lumps(seed * 0.37 + 1, 0.07)))
            x += half * 2 + 0.02
            k += 1
    return m


def stone_wall_far():
    m = Model()
    m.add("rock", cuboid((0, 0.3, 0), (8.8, 0.6, 0.42)))
    return m


def block(mat):
    """A unit cube on its base, stretched by placement into a bridge's pier, deck, pylon or stay."""
    m = Model()
    m.add(mat, cuboid((0, 0.5, 0), (1, 1, 1)))
    return m


def fish_crates():
    """Fish crates stacked on the quay: wooden ones three high, a few plastic ones beside them, 1.6 m along x."""
    m = Model()
    for k, (x, z, high) in enumerate([(-0.4, 0.0, 3), (0.35, 0.05, 2), (-0.35, 0.62, 1)]):
        for h in range(high):
            y = 0.14 + h * 0.29
            m.add("timber", cuboid((x, y, z), (0.7, 0.26, 0.5)))
            m.add("iron", cuboid((x, y + 0.1, z), (0.64, 0.04, 0.44)))
    for k, (x, z) in enumerate([(0.45, 0.62), (0.45, -0.6)]):
        m.add("sprintPaint" if k else "red", cuboid((x, 0.15, z), (0.6, 0.3, 0.42)))
    return m


def net_heap():
    """A heap of green nets with a line of red and white floats over it, 2 m across."""
    m = Model()
    m.add("shutter", ellipsoid((0, 0.05, 0), (1.0, 0.42, 0.75), 6, 10, displace=lambda u: 0.12 * math.sin(u.x * 9 + u.z * 7)))
    for k in range(7):
        a = -1.1 + k * 0.37
        x, z = math.cos(a) * 0.7, math.sin(a) * 0.5
        y = 0.05 + 0.42 * math.sqrt(max(0.0, 1 - (x / 1.0) ** 2 - (z / 0.75) ** 2)) + 0.04
        m.add("red" if k % 2 else "paint", ellipsoid((x, y, z), (0.09, 0.08, 0.09), 4, 6))
    return m


def lobster_pots():
    """Four lobster pots, two stacked: timber bases under iron hoops, 1.5 m along x."""
    m = Model()
    for x, y in ((-0.45, 0.0), (0.4, 0.0), (-0.45, 0.42), (0.1, 0.0)):
        z = 0.55 if x == 0.1 else 0.0
        m.add("timber", cuboid((x, y + 0.03, z), (0.7, 0.06, 0.5)))
        for k in range(3):
            hx = x - 0.28 + k * 0.28
            pts = [v3(hx, y + 0.06 + 0.34 * math.sin(a), z + 0.24 * math.cos(a)) for a in (i / 6 * math.pi for i in range(7))]
            m.add("iron", loft(pts, [0.012] * 7, 4, up=(1, 0, 0)))
        m.add("iron", tube((x - 0.33, y + 0.4, z), (x + 0.33, y + 0.4, z), 0.012, 4))
    return m


def mooring_buoy():
    """A white mooring buoy afloat, half under at y = 0, with its ring on top."""
    m = Model()
    m.add("paint", ellipsoid((0, 0.0, 0), (0.45, 0.4, 0.45), 6, 10))
    m.add("iron", loft([v3(0.12 * math.cos(a), 0.45, 0.12 * math.sin(a)) for a in (i / 8 * 2 * math.pi for i in range(9))], [0.02] * 9, 4))
    return m


def channel_buoy(colour):
    """A channel buoy afloat: a can on a float, a cage on top with its topmark; red to port, green to starboard."""
    m = Model()
    m.add(colour, loft([v3(0, -0.4, 0), v3(0, 0.25, 0)], [0.6, 0.6], 10))
    m.add(colour, loft([v3(0, 0.25, 0), v3(0, 1.4, 0)], [0.32, 0.22], 8))
    for k in range(3):
        a = k / 3 * 2 * math.pi
        m.add("iron", tube((0.2 * math.cos(a), 1.4, 0.2 * math.sin(a)), (0.05 * math.cos(a), 2.2, 0.05 * math.sin(a)), 0.02, 4))
    m.add(colour, cuboid((0, 2.3, 0), (0.3, 0.3, 0.3)) if colour == "red" else loft([v3(0, 2.15, 0), v3(0, 2.5, 0)], [0.18, 0.01], 6))
    m.add("lamp", ellipsoid((0, 2.6, 0), (0.07, 0.09, 0.07), 4, 6))
    return m


def harbour_light():
    """The light at a harbour's mouth: a white iron tower on a rock footing, its gallery and a lit lantern under a red
    cap, 6 m tall."""
    m = Model()
    m.add("rock", cuboid((0, -0.6, 0), (2.4, 1.6, 2.4)))
    m.add("paint", loft([v3(0, 0.2, 0), v3(0, 4.4, 0)], [0.55, 0.38], 10))
    for y in (1.4, 2.8):
        m.add("red", loft([v3(0, y, 0), v3(0, y + 0.5, 0)], [0.5, 0.47], 10))
    m.add("iron", loft([v3(0, 4.4, 0), v3(0, 4.52, 0)], [0.75, 0.75], 12))
    for k in range(8):
        a = k / 8 * 2 * math.pi
        m.add("iron", tube((0.72 * math.cos(a), 4.52, 0.72 * math.sin(a)), (0.72 * math.cos(a), 5.0, 0.72 * math.sin(a)), 0.02, 4))
    m.add("lamp", loft([v3(0, 4.52, 0), v3(0, 5.3, 0)], [0.36, 0.36], 10))
    m.add("red", loft([v3(0, 5.3, 0), v3(0, 5.75, 0), v3(0, 5.95, 0)], [0.45, 0.2, 0.02], 10))
    return m


HARBOUR = [("harbour_crates", "Fish crates", fish_crates, {}), ("harbour_nets", "Heap of nets", net_heap, {}),
           ("harbour_pots", "Lobster pots", lobster_pots, {}), ("mooring_buoy", "Mooring buoy", mooring_buoy, {"afloat": True}),
           ("channel_buoy_red", "Channel buoy, red", lambda: channel_buoy("red"), {"afloat": True}),
           ("channel_buoy_green", "Channel buoy, green", lambda: channel_buoy("sprintPaint"), {"afloat": True})]

MODELS = (
    [("props", f"digit_{k}", f"digit-{k}", f"Sign digit {k}", lambda k=k: glyph(k), {"pivot": "free"}) for k in range(10)]
    + [("props", "digit_percent", "digit-10", "Sign percent", lambda: glyph(10), {"pivot": "free"}),
       ("props", "kilometre_stone", "kmMarker-0", "Kilometre stone", kilometre_stone),
       ("props", "hairpin_plate", "hairpinSign-0", "Hairpin plate", hairpin_plate),
       ("props", "chevron_right", "hairpinSign-1", "Chevron board, right-hand bend", lambda: chevron_board(True)),
       ("props", "chevron_left", "hairpinSign-2", "Chevron board, left-hand bend", lambda: chevron_board(False))]
    + [("props", f"segment_board_{m}", f"segmentBoard-{k}", f"Segment board {m} m", lambda m=m: segment_board(m))
       for k, m in enumerate(BOARD_METRES)]
    + [("props", f"start_line_{n}", f"startLine-{k}", f"Start line, {n}", lambda s=s: line(s, False)) for k, (n, s) in enumerate(LINE_SPANS)]
    + [("props", f"finish_line_{n}", f"finishLine-{k}", f"Finish line, {n}", lambda s=s: line(s, True)) for k, (n, s) in enumerate(LINE_SPANS)]
    + [("props", "cafe_terrace", "climbFeature-1", "Café terrace", cafe_terrace),
       ("props", "pass_sign", "climbFeature-2", "Pass sign", pass_sign)]
    + [("props", f"quay_{n}", f"quay-{k}", f"Quay, {n}", lambda k=k: quay(k)) for k, n in enumerate(["plain", "bollard", "ladder"])]
    + [("props", stem, f"parapet-{k}", name, lambda kind=kind: parapet(kind)) for k, (stem, kind, name) in enumerate([
        ("parapet_stone", "stone", "Stone parapet"), ("barrier_timber", "timber", "Timber barrier"), ("sea_wall", "sea", "Sea wall"),
        ("parapet_low_a", "low", "Low dry-stone parapet"), ("parapet_low_b", "low", "Low dry-stone parapet, grey")])]
    + [("props", "guard_rail", "parapet-5", "Steel guard rail", guard_rail)]
    + [("props", "snow_pole", "snowPole-0", "Snow pole", snow_pole),
       ("props", "boardwalk_railing", "railing-0", "Boardwalk railing", railing),
       ("props", "stone_wall", "stoneWall-0", "Dry-stone wall", stone_wall, {"far": stone_wall_far}),
       ("props", "bridge_pier_concrete", "pier-0", "Bridge pier, concrete", lambda: block("wall")),
       ("props", "bridge_pier_stone", "pier-1", "Bridge pier, stone", lambda: block("rock")),
       ("props", "bridge_deck_concrete", "deck-0", "Bridge deck, concrete", lambda: block("wall")),
       ("props", "bridge_deck_stone", "deck-1", "Bridge deck, stone", lambda: block("rock")),
       ("props", "bridge_pylon", "pylon-0", "Bridge pylon", lambda: block("wall")),
       ("props", "bridge_cable", "cable-0", "Bridge stay", lambda: block("iron"))]
    + [("props", stem, f"harbourProp-{k}", name, near, extra) for k, (stem, name, near, extra) in enumerate(HARBOUR)]
    + [("props", "harbour_light", "harbourLight-0", "Harbour light", harbour_light)]
)
