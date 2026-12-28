#!/usr/bin/env python3
"""Downloads Quaternius's Farm Animals pack (CC0 1.0) into world/.cache/quaternius-farm for make_animals.py.

    python3 -I world/tools/fetch_animals.py
"""
import hashlib
import pathlib
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent / ".cache" / "quaternius-farm"
URL = "https://opengameart.org/sites/default/files/Farm%20Animals%20by%20%40Quaternius.zip"
MD5 = "ac64d8a74a105c0492d1f75fb261107a"


def main() -> None:
    ROOT.mkdir(parents=True, exist_ok=True)
    archive = ROOT / "farm.zip"
    if not archive.exists() or hashlib.md5(archive.read_bytes()).hexdigest() != MD5:
        request = urllib.request.Request(URL, headers={"User-Agent": "Mozilla/5.0"})
        archive.write_bytes(urllib.request.urlopen(request).read())
    if hashlib.md5(archive.read_bytes()).hexdigest() != MD5:
        raise SystemExit("farm.zip doesn't match its checksum")
    with zipfile.ZipFile(archive) as z:
        z.extractall(ROOT / "src")
    print(ROOT / "src")


main()
