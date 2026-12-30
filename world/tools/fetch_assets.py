#!/usr/bin/env python3
"""Downloads the Poly Haven sources (CC0) make_foliage_cards.py cuts its leaf cards from into world/assets/polyhaven,
checking each file's md5. The ride engine loads none of them: it draws from the generated files.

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

# (id, resolution, maps): leaf and needle atlases (4k, so single leaves stay sharp).
TEXTURES = [
    ("tree_small_02", "4k", ["leaves_diff", "leaves_alpha", "leaves_nor_gl"]),
    ("fir_sapling_medium", "4k", ["twigs_diff", "twigs_alpha", "twigs_nor_gl"]),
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
    for asset, res, maps in TEXTURES:
        files = get_json(API + asset)
        for m in maps:
            f = files[m][res]["jpg"]
            fetch(f["url"], f["md5"], ROOT / "textures" / asset / pathlib.Path(f["url"]).name)


if __name__ == "__main__":
    main()
