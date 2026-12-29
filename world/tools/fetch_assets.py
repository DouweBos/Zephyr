#!/usr/bin/env python3
"""Downloads Zephyr World's Poly Haven assets (CC0) into world/assets/polyhaven, checking each file's md5.

    python3 -I world/tools/fetch_assets.py            # what the world loads
    python3 -I world/tools/fetch_assets.py --tools    # also the sources make_foliage_cards.py and make_grass_atlas.py cut from

Assets already present with the right checksum are skipped, so it's cheap to rerun.
"""
import hashlib
import json
import pathlib
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent / "assets" / "polyhaven"
API = "https://api.polyhaven.com/files/"

# (id, resolution, maps). The painted look draws its colours itself, so the world takes only relief and roughness.
HDRIS: list[tuple[str, str]] = []
TEXTURES = [
    # Terrain and asphalt relief.
    ("leafy_grass", "2k", ["nor_gl"]),
    ("forrest_ground_01", "2k", ["nor_gl"]),
    ("aerial_rocks_02", "2k", ["nor_gl"]),
    ("coast_sand_01", "2k", ["nor_gl"]),
    ("asphalt_02", "2k", ["nor_gl"]),
    # Bark under its painted colour; plaster creases on the farm buildings.
    ("jolcham_oak_bark_01", "2k", ["nor_gl", "Rough"]),
    ("bark_willow", "2k", ["nor_gl", "Rough"]),
    ("pine_bark", "2k", ["nor_gl", "Rough"]),
    ("white_plaster_02", "1k", ["nor_gl"]),
    # Kit fabrics: their weave as normal and roughness under the kit's own colours.
    ("bi_stretch", "1k", ["nor_gl", "Rough"]),
    ("cotton_jersey", "1k", ["nor_gl", "Rough"]),
]
# (id, resolution). Models come as glTF with their textures.
MODELS = [
    ("rock_moss_set_01", "1k"),
    ("rock_moss_set_02", "1k"),
]
# The tools' sources: leaf and needle atlases (4k, so single leaves stay sharp) and the plants the grass atlas is drawn
# from. Never loaded by the world.
TOOL_TEXTURES = [
    ("tree_small_02", "4k", ["leaves_diff", "leaves_alpha", "leaves_nor_gl"]),
    ("fir_sapling_medium", "4k", ["twigs_diff", "twigs_alpha", "twigs_nor_gl"]),
]
TOOL_MODELS = [
    ("grass_medium_01", "1k"),
    ("grass_medium_02", "1k"),
    ("celandine_01", "1k"),
    ("dandelion_01", "1k"),
    ("periwinkle_plant", "1k"),
    ("weed_plant_02", "1k"),
    ("nettle_plant", "1k"),
    ("fern_02", "1k"),
    ("shrub_03", "1k"),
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
    tools = "--tools" in sys.argv[1:]
    textures = TEXTURES + (TOOL_TEXTURES if tools else [])
    models = MODELS + (TOOL_MODELS if tools else [])
    for asset, res in HDRIS:
        f = get_json(API + asset)["hdri"][res]["hdr"]
        fetch(f["url"], f["md5"], ROOT / "hdri" / f"{asset}_{res}.hdr")
    for asset, res, maps in textures:
        files = get_json(API + asset)
        for m in maps:
            f = files[m][res]["jpg"]
            fetch(f["url"], f["md5"], ROOT / "textures" / asset / pathlib.Path(f["url"]).name)
    for asset, res in models:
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
