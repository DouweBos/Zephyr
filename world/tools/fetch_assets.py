#!/usr/bin/env python3
"""Downloads Zephyr World's Poly Haven assets (CC0) into world/assets/polyhaven, checking each file's md5.

    python3 -I world/tools/fetch_assets.py

Assets already present with the right checksum are skipped, so it's cheap to rerun.
"""
import hashlib
import json
import pathlib
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent / "assets" / "polyhaven"
API = "https://api.polyhaven.com/files/"

# (kind, id, resolution). Models come as glTF with their textures; textures as the maps listed.
HDRIS: list[tuple[str, str]] = []
TEXTURES = [
    ("leafy_grass", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("sparse_grass", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("forrest_ground_01", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("rock_face_03", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("asphalt_02", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("red_brick_floor", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("concrete_floor_02", "1k", ["Diffuse", "nor_gl", "Rough"]),
    ("jolcham_oak_bark_01", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("bark_willow", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("pine_bark", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("coast_sand_01", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("aerial_rocks_02", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("aerial_grass_rock", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("snow_02", "1k", ["Diffuse", "nor_gl", "Rough"]),
    ("white_plaster_02", "1k", ["Diffuse", "nor_gl", "Rough"]),
    ("clay_roof_tiles_02", "2k", ["Diffuse", "nor_gl", "Rough"]),
    ("castle_brick_07", "1k", ["Diffuse", "nor_gl", "Rough"]),
    # The classic climbs' rubble-stone houses, chapel and pass hotels.
    ("old_stone_wall", "1k", ["Diffuse", "nor_gl", "Rough"]),
    ("white_sandstone_blocks_02", "1k", ["Diffuse", "nor_gl", "Rough"]),
    # Road surfaces: setts for the cobbled sectors, compacted gravel with loose stones for gravel tracks, weathered
    # deck planks, clay klinkers; each with its height map for parallax.
    ("cobblestone_floor_001", "2k", ["Diffuse", "nor_gl", "Rough", "Displacement"]),
    ("gravel_ground_01", "2k", ["Diffuse", "nor_gl", "Displacement"]),
    ("gravel_floor_02", "2k", ["Diffuse", "nor_gl"]),
    ("weathered_planks", "2k", ["Diffuse", "nor_gl", "Rough", "Displacement"]),
    ("brick_pavement", "2k", ["Diffuse", "nor_gl", "Rough", "Displacement"]),
    # Kit fabrics: their weave as normal and roughness under the kit's own colours.
    ("bi_stretch", "1k", ["nor_gl", "Rough"]),
    ("cotton_jersey", "1k", ["nor_gl", "Rough"]),
    # Leaf and needle atlases from Poly Haven's trees, cut into cluster cards by make_foliage_cards.py (4k, so single
    # leaves stay sharp).
    ("tree_small_02", "4k", ["leaves_diff", "leaves_alpha", "leaves_nor_gl"]),
    ("fir_sapling", "2k", ["twigs_diff", "twigs_alpha", "twigs_nor_gl"]),
    ("fir_sapling_medium", "4k", ["twigs_diff", "twigs_alpha", "twigs_nor_gl"]),
]
MODELS = [
    ("island_tree_02", "1k"),
    ("shrub_02", "1k"),
    ("grass_medium_02", "1k"),
    ("celandine_01", "1k"),
    ("rock_moss_set_01", "1k"),
    ("rock_moss_set_02", "1k"),
    ("shrub_01", "1k"),
    ("shrub_03", "1k"),
    ("shrub_04", "1k"),
    ("dandelion_01", "1k"),
    ("nettle_plant", "1k"),
    ("fern_02", "1k"),
    ("grass_bermuda_01", "1k"),
    ("grass_medium_01", "1k"),
    ("weed_plant_02", "1k"),
    ("periwinkle_plant", "1k"),
    ("boulder_01", "1k"),
    ("stone_01", "1k"),
    ("tree_stump_01", "1k"),
    ("fir_sapling_medium", "1k"),
]


def open_url(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "zephyr-world-assets/1.0"}))


def get_json(url):
    with open_url(url) as response:
        return json.load(response)


def fetch(url, md5, dest):
    if dest.exists() and hashlib.md5(dest.read_bytes()).hexdigest() == md5:
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    with open_url(url) as response:
        data = response.read()
    if hashlib.md5(data).hexdigest() != md5:
        sys.exit(f"checksum mismatch: {url}")
    dest.write_bytes(data)
    print("fetched", dest.relative_to(ROOT))


def main():
    for asset, res in HDRIS:
        f = get_json(API + asset)["hdri"][res]["hdr"]
        fetch(f["url"], f["md5"], ROOT / "hdri" / f"{asset}_{res}.hdr")
    for asset, res, maps in TEXTURES:
        files = get_json(API + asset)
        for m in maps:
            f = files[m][res]["jpg"]
            fetch(f["url"], f["md5"], ROOT / "textures" / asset / pathlib.Path(f["url"]).name)
    for asset, res in MODELS:
        files = get_json(API + asset)
        g = files["gltf"][res]["gltf"]
        folder = ROOT / "models" / asset
        fetch(g["url"], g["md5"], folder / pathlib.Path(g["url"]).name)
        for path, f in g.get("include", {}).items():
            fetch(f["url"], f["md5"], folder / path)
        # The glTF leaves out a plant's cut-out mask; it comes as its own map.
        if "Alpha" in files:
            alpha = files["Alpha"].get(res) or next(iter(files["Alpha"].values()))
            f = alpha["jpg"]
            fetch(f["url"], f["md5"], folder / "textures" / f"{asset}_alpha_{res}.jpg")


if __name__ == "__main__":
    main()
