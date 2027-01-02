# Builds every model the world places that isn't a key building (make_buildings.py) as modelled glTF (decision 112) to
# assets/models/<category>/: town and climb houses, landmarks, signs, arches, road furniture, boats, the windmill's
# sails, rocks, the regions' plants and ice, the tunnels' portals, lining and lamps, and the gravel tracks' furniture.
# Each <id>.glb near, <id>_mid.glb and <id>_far.glb, and <id>.json naming
# the kind and variant it replaces, in that kind's frame (y up, ground at y = 0, as the world places it).
# Run: blender -b --disable-autoexec -P world/tools/make_scenery.py [-- <id> ...]
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from buildings_kit import reset  # noqa: E402
from scenery_kit import export  # noqa: E402
import scenery_houses as houses  # noqa: E402
import scenery_landmarks as landmarks  # noqa: E402
import scenery_nature as nature  # noqa: E402
import scenery_parked as parked  # noqa: E402
import scenery_props as props  # noqa: E402
import scenery_road as road  # noqa: E402
import scenery_portals as portals  # noqa: E402
import scenery_locks as locks  # noqa: E402
import scenery_seafront as seafront  # noqa: E402
import scenery_tunnels as tunnels  # noqa: E402
import scenery_tracks as tracks  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "models"))
TOWN = ["town_stepped_brick", "town_neck_cafe", "town_neck_balcony", "town_cornice_shop", "town_pitched_brick",
        "town_cornice_stone", "town_stepped_cafe", "town_pitched_balcony", "town_neck_stone", "town_stepped_shop"]
CLIMB = [("stone_house", 0), ("tall_stone_house", 1), ("plaster_house", 2), ("apartments", 4), ("pass_hotel", 5),
         ("farmhouse", 6), ("barn", 7)]


def everything():
    """(category, id, replaces, name, near, extras): `near` builds the model; extras are the sidecar's, bar a `mid` or
    `far` that builds the model's own lighter level."""
    out = []
    for k, (stem, style) in enumerate(zip(TOWN, houses.TOWN_HOUSES)):
        out.append(("buildings", stem, f"house-{k + 6}", stem.replace("_", " ").capitalize(),
                    lambda s=style: houses.town_house(**s), {"far": lambda s=style: houses.far_town_house(**s)}))
    for stem, variant in CLIMB:
        out.append(("buildings", stem, f"climbHouse-{variant}", stem.replace("_", " ").capitalize(),
                    lambda s=stem: houses.climb_house(s), {"far": lambda s=stem: houses.far_climb_house(s),
                                                            **houses.CLIMB_MIDS.get(stem, {})}))
    models = landmarks.MODELS + props.MODELS + road.MODELS + nature.MODELS + parked.MODELS + seafront.MODELS + portals.MODELS + locks.MODELS + tunnels.MODELS + tracks.MODELS
    for category, stem, replaces, name, near, *extra in models:
        out.append((category, stem, replaces, name, near, extra[0] if extra else {}))
    return out


def levels(near, mid, far, buildings):
    """Mid drops the fine work (a building's frames and glazing bars, a prop's rungs, wires and chair legs); far keeps
    the big masses. A model may bring its own mid or far."""
    thin = 0.17 if buildings else 0.07
    if mid is None:
        mid = near.pruned(lambda _, p: p.size()[1] >= thin and p.size()[2] >= 0.15)
    if far is None:
        far = mid.pruned(lambda _, p: p.size()[1] >= 0.15 and p.size()[2] >= 1.0)
    mid = mid if mid.triangles() else near
    return {"near": near, "mid": mid, "far": far if far.triangles() else mid}


def write(category, stem, replaces, name, near, extra):
    folder = os.path.join(OUT, category)
    os.makedirs(folder, exist_ok=True)
    extra = dict(extra)
    mid, far = extra.pop("mid", None), extra.pop("far", None)
    sidecar = {"name": name, "replaces": replaces, **extra}
    counts = {}
    built = levels(near(), mid() if mid else None, far() if far else None, category == "buildings")
    for level, model in built.items():
        suffix = "" if level == "near" else "_" + level
        counts[level], base = export(model, os.path.join(folder, f"{stem}{suffix}.glb"), f"{stem}{suffix}")
        if level == "near" and base < -0.01 and "pivot" not in extra:
            # Plinths, posts and walls reach below ground by design, to meet the slope they stand on.
            sidecar["foundation"] = round(-base, 2)
    with open(os.path.join(folder, f"{stem}.json"), "w") as f:
        json.dump(sidecar, f, indent=2)
        f.write("\n")
    print("MODEL", f"{category}/{stem}", replaces, counts)


def main():
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    reset()
    for entry in everything():
        stem = entry[1]
        if not only or stem in only or any(o.endswith("*") and stem.startswith(o[:-1]) for o in only):
            write(*entry)


main()
