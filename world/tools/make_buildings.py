# Builds Aeolia's and the climbs' key buildings and props as modelled glTF (decision 112) to assets/models/<category>/:
# each <id>.glb near, <id>_mid.glb and <id>_far.glb, and <id>.json naming it and the code model it replaced. Each keeps
# the code model's frame and footprint (y up, ground at y = 0, as the app places it), so placements carry over.
# Run: blender -b --disable-autoexec -P world/tools/make_buildings.py [-- <id> ...]
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from buildings_kit import Model, reset  # noqa: E402
from buildings_heuvelland import HOUSES as HEUVELLAND  # noqa: E402
from buildings_heuvelland_farm import FARM  # noqa: E402
from buildings_heuvelland_ruins import RUINS  # noqa: E402
from buildings_heuvelland_sacred import SACRED  # noqa: E402
from buildings_landmarks import LANDMARKS  # noqa: E402
from buildings_parts import Facade, chimney, door, gabled_block, roof, window  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "models"))
LEVELS = ("near", "mid", "far")


def house(width, length, height, pitch=0.45, shutters=False, finish="wall", warehouse=False):
    """Village houses (HouseModel.swift's frame): walls on a stone plinth, gables, a tiled roof, windows in bays along
    the long sides (±x), a door in the middle bay, a chimney through the lee slope."""
    def build(level):
        m = Model()
        w, l, h, rise = width, length, height, width * pitch
        gabled_block(m, w, l, h, rise - 0.14, finish)
        rows = [1.55, 4.15, 6.75] if h > 7.2 else [1.55, 4.15] if h > 4.6 else [1.55]
        lintel = "rock" if finish != "wall" else None
        reveal = finish
        for side in (-1, 1):
            face = Facade((side * w / 2, 0, 0), (side, 0, 0), (0, 0, -side))
            bays = max(2, int((l - 1.2) / 2.3))
            for bay in range(bays):
                along = (bay + 0.5) / bays * l - l / 2
                for row, y in enumerate(rows):
                    if row == 0 and bay == bays // 2:
                        if warehouse:
                            loading_door(m, face, along, level, 2.6, 3.4)
                        else:
                            door(m, face, along, level)
                    elif warehouse and bay == bays // 2:
                        loading_door(m, face, along, level, 1.6, 2.2, y - 1.1)
                    else:
                        window(m, face, along, y, 1.05, 1.35 if row == 0 else 1.15, level, shutters, lintel=lintel, reveal=reveal, bars=not warehouse)
            end = Facade((0, 0, side * l / 2), (0, 0, side), (side, 0, 0))
            for row, y in enumerate(rows):
                for along in (-w * 0.24, w * 0.24):
                    window(m, end, along, y, 0.95, 1.3 if row == 0 else 1.1, level, shutters, lintel=lintel, reveal=reveal, bars=not warehouse)
            window(m, end, 0, h + rise * 0.36, 0.7, 0.8, level, reveal=reveal)
        plinth = 0.45
        m.box((0, (plinth - 1.0) / 2, 0), (w + 0.12, plinth + 1.0, l + 0.12), "rock", skip=("-y",))
        roof(m, (0, h, 0), w, l, rise, level)
        chimney(m, w * 0.2, l * 0.28, h + rise * 0.4, h + rise + 0.9, level, "brick" if finish != "rock" else "rock")
        if warehouse and level != "far":
            # The hoist beam out over the loading doors.
            m.beam((w / 2 - 0.2, h + rise * 0.55, 0), (w / 2 + 1.2, h + rise * 0.55, 0), 0.25, "timber")
        return m
    return build


def loading_door(m, face, along, level, wide, tall, base=0.0):
    """A warehouse's timber loading doors, boarded, in a brick arch."""
    y = base + tall / 2 + 0.3
    if level == "near":
        face.pocket(m, along, y, wide, tall, 0.3, "brick")
        face.box(m, along, y, wide, tall, 0.06, -0.18, "timber")
        for k in (-1, 1):
            face.box(m, along, y + k * tall * 0.3, wide, 0.12, 0.04, -0.14, "timber")
        face.box(m, along, y, 0.06, tall, 0.05, -0.13, "timber")
        face.box(m, along, y + tall / 2 + 0.15, wide + 0.4, 0.3, 0.06, 0.03, "rock")
    else:
        face.box(m, along, y, wide, tall, 0.03, 0.03 if level == "mid" else 0.02, "timber")


HOUSES = {
    # HouseModel.swift's styles, by the code model each replaces.
    "village_house": ("house-0", "Village house", house(7, 10, 5.2)),
    "square_house": ("house-1", "Square shuttered house", house(8, 7, 6, pitch=0.5, shutters=True)),
    "long_cottage": ("house-2", "Long cottage", house(6.5, 12, 3.4, pitch=0.6)),
    "shuttered_house": ("house-3", "Shuttered house", house(7.5, 9, 5.8, pitch=0.4, shutters=True)),
    "cottage": ("house-4", "Cottage", house(6, 9, 3.1, pitch=0.75)),
    "warehouse": ("house-5", "Harbour warehouse", house(12, 16, 9.2, pitch=0.3, finish="brick", warehouse=True)),
    # A lock-keeper's dyke house: one storey of brick under a steep tiled roof, beside the chamber.
    "lock_keeper_house": ("lockHouse-0", "Lock-keeper's house", house(6, 8, 3.0, pitch=0.75, finish="brick")),
}


def write(category, stem, replaces, name, build):
    folder = os.path.join(OUT, category)
    os.makedirs(folder, exist_ok=True)
    counts = {}
    sidecar = {"name": name, "replaces": replaces}
    for level in LEVELS:
        model = build(level)
        if model is None:
            continue
        suffix = "" if level == "near" else "_" + level
        counts[level] = model.export(os.path.join(folder, f"{stem}{suffix}.glb"), f"{stem}{suffix}")
        if level == "near" and model.base < -0.01:
            # Plinths and terraces reach below ground by design, to meet the slope they stand on.
            sidecar["foundation"] = round(-model.base, 2)
    with open(os.path.join(folder, f"{stem}.json"), "w") as f:
        json.dump(sidecar, f, indent=2)
        f.write("\n")
    print("MODEL", f"{category}/{stem}", replaces, counts)


def main():
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    reset()
    everything = [("buildings", stem, *spec) for stem, spec in HOUSES.items()] + LANDMARKS + HEUVELLAND + FARM + SACRED + RUINS
    for category, stem, replaces, name, build in everything:
        if not only or stem in only:
            write(category, stem, replaces, name, build)


main()
