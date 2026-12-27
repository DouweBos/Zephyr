#!/usr/bin/env python3
"""Builds Zephyr Ride's classic-climb islands from open data, ahead of time, so rides stay offline.

    python3 -m venv /tmp/climbs-venv && /tmp/climbs-venv/bin/pip install numpy tifffile imagecodecs
    /tmp/climbs-venv/bin/python -I world/tools/make_climbs.py --cache /tmp/zephyr-climbs [climb ids]

For each climb: the road from OpenStreetMap (Overpass API, ODbL), the ground from the Copernicus GLO-30 DEM
(its open AWS bucket), land cover from OSM landuse/natural tags. Writes one JSON per climb to
Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs/, in metres east/north of the climb's start.
"""
import argparse
import base64
import heapq
import json
import math
import pathlib
import sys
import time
import urllib.parse
import urllib.request
import zlib

import numpy as np
import tifffile

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs"
OVERPASS = "https://overpass-api.de/api/interpreter"
DEM = "https://copernicus-dem-30m.s3.amazonaws.com/{n}/{n}.tif"
AGENT = "zephyr-climb-builder/1.0"

# Published stats each climb is checked against; `ref`/`names` pick its road out of the OSM graph.
CLIMBS = {
    "ventoux-bedoin": dict(
        name="Mont Ventoux", side="from Bédoin", country="France",
        start=(44.1236, 5.1799), end=(44.17405, 5.27870), ref={"D 974", "D974"}, names=set(),
        via=[(44.15234, 5.31899)],  # Chalet Reynard
        published=dict(lengthKm=21.8, gainM=1617, averagePct=7.43, maxPct=10.5, startM=293, summitM=1910,
                       source="Wikipedia 'Mont Ventoux' (Bédoin: 21.8 km, 1617 m, 7.43%, steepest km 10.5%)")),
    "alpe-dhuez": dict(
        name="Alpe d'Huez", side="from Le Bourg-d'Oisans", country="France",
        start=(45.0565, 6.0300), end=(45.0918, 6.0706), trim=True, ref={"D 211", "D211"}, names={"Avenue du Rif Nel"},
        published=dict(lengthKm=13.8, gainM=1120, averagePct=8.1, maxPct=13, startM=740, summitM=1860,
                       source="Wikipedia 'Alpe d'Huez' (13.8 km, 1120 m, 8.1%, max 13%, 21 hairpins)")),
    "stelvio-prato": dict(
        name="Passo dello Stelvio", side="from Prato allo Stelvio", country="Italy",
        start=(46.6189, 10.5925), end=(46.52857, 10.45329), trim="top", ref={"SS38", "SS 38"}, names={"Stilfser Joch Straße"},
        published=dict(lengthKm=24.8, gainM=1846, averagePct=7.4, maxPct=11, startM=911, summitM=2757,
                       source="cyclingcols.com 'Stelvio' (Prato: 24.8 km, 1846 m, 7.4%); bikeraceinfo.com (max 11%, "
                              "48 hairpins)")),
    "koppenberg": dict(
        name="Koppenberg", side="from Melden", country="Belgium",
        start=(50.8150, 3.5600), end=(50.81100, 3.59100), pin=False, smooth=2, ref=set(), names={"Koppenberg"},
        published=dict(lengthKm=0.6, gainM=64, averagePct=11.6, maxPct=22, startM=14, summitM=77,
                       source="Wikipedia 'Koppenberg' (600 m at 11.6%, max 22%, cobbled)"),
        cobbled=True),
}

GRID_M = 30.0
MARGIN_M = 2600.0
COVER_M = 60.0
ROADS = "motorway|trunk|primary|secondary|tertiary|unclassified|residential|service|track"


def fetch(url, data=None, path=None):
    if path and path.exists():
        return path
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, data=data, headers={"User-Agent": AGENT})
            with urllib.request.urlopen(req, timeout=600) as r:
                body = r.read()
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(body)
            return path
        except Exception as e:  # Overpass rate-limits with 429/504: back off politely.
            print(f"  retry {attempt + 1}: {e}", file=sys.stderr)
            time.sleep(20 * (attempt + 1))
    raise SystemExit(f"failed: {url}")


def overpass(query, path):
    return json.loads(fetch(OVERPASS, urllib.parse.urlencode({"data": query}).encode(), path).read_bytes())


class Frame:
    """Local equirectangular metres around the climb's start: x east, y north."""

    def __init__(self, lat0, lon0):
        self.lat0, self.lon0 = lat0, lon0
        self.kx = 111_320 * math.cos(math.radians(lat0))
        self.ky = 110_540

    def xy(self, lat, lon):
        return ((lon - self.lon0) * self.kx, (lat - self.lat0) * self.ky)

    def latlon(self, x, y):
        return (self.lat0 + y / self.ky, self.lon0 + x / self.kx)


def road_path(climb, frame, cache):
    """Cheapest path from start to finish, roads carrying the climb's ref or name costing a sixth of the rest."""
    (la, lo), (lb, lob) = climb["start"], climb["end"]
    stops = [climb["start"], *climb.get("via", []), climb["end"]]
    pad = 0.03
    s, n = min(p[0] for p in stops) - pad, max(p[0] for p in stops) + pad
    w, e = min(p[1] for p in stops) - pad, max(p[1] for p in stops) + pad
    q = f'[out:json][timeout:120];way["highway"~"^({ROADS})$"]({s},{w},{n},{e});out body geom;'
    data = overpass(q, cache / "roads.json")
    nodes, edges = {}, {}
    for way in data["elements"]:
        tags = way.get("tags", {})
        refs = {r.strip() for r in tags.get("ref", "").split(";")}
        preferred = bool(refs & climb["ref"]) or tags.get("name") in climb["names"]
        cost = 1.0 if preferred else 6.0
        ids, geom = way["nodes"], way["geometry"]
        for (a, ga), (b, gb) in zip(zip(ids, geom), zip(ids[1:], geom[1:])):
            nodes[a], nodes[b] = (ga["lat"], ga["lon"]), (gb["lat"], gb["lon"])
            pa, pb = frame.xy(*nodes[a]), frame.xy(*nodes[b])
            d = math.hypot(pb[0] - pa[0], pb[1] - pa[1])
            surface = SURFACES.get(tags.get("surface"), "asphalt")
            edges.setdefault(a, []).append((b, d * cost, surface))
            edges.setdefault(b, []).append((a, d * cost, surface))

    def nearest(lat, lon):
        p = frame.xy(lat, lon)
        return min(nodes, key=lambda k: math.dist(frame.xy(*nodes[k]), p))

    def leg(src, dst):
        dist, prev, heap = {src: 0.0}, {}, [(0.0, src)]
        while heap:
            d, u = heapq.heappop(heap)
            if u == dst:
                break
            if d > dist.get(u, 1e18):
                continue
            for v, c, _ in edges.get(u, []):
                if d + c < dist.get(v, 1e18):
                    dist[v], prev[v] = d + c, u
                    heapq.heappush(heap, (d + c, v))
        path, u = [dst], dst
        while u != src:
            u = prev[u]
            path.append(u)
        return list(reversed(path))

    ids = [nearest(*p) for p in stops]
    path = [ids[0]]
    for a, b in zip(ids, ids[1:]):
        path += leg(a, b)[1:]
    surfaces = [next(e[2] for e in edges[a] if e[0] == b) for a, b in zip(path, path[1:])]
    return [frame.xy(*nodes[k]) for k in path], surfaces


SURFACES = {"sett": "cobbles", "cobblestone": "cobbles", "unhewn_cobblestone": "cobbles", "paving_stones": "bricks",
            "gravel": "gravel", "fine_gravel": "gravel", "compacted": "gravel", "unpaved": "gravel"}


def surface_stretches(line, surfaces, keep, spacing=10.0):
    """OSM's surface per edge, as stretches along the resampled road in metres (asphalt left out)."""
    pts = np.array(line)
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])
    out = []
    for (a, b), surface in zip(zip(s, s[1:]), surfaces):
        a, b = a - keep * spacing, b - keep * spacing
        if surface == "asphalt" or b <= 0:
            continue
        if out and out[-1][2] == surface and abs(out[-1][1] - a) < 1:
            out[-1][1] = round(b, 1)
        else:
            out.append([round(max(0, a), 1), round(b, 1), surface])
    return [o for o in out if o[1] - o[0] >= 30]


def resample(line, spacing=10.0):
    pts = np.array(line)
    seg = np.hypot(*np.diff(pts, axis=0).T)
    s = np.concatenate([[0], np.cumsum(seg)])
    count = max(1, round(s[-1] / spacing))
    t = np.linspace(0, s[-1], count + 1)
    return np.stack([np.interp(t, s, pts[:, 0]), np.interp(t, s, pts[:, 1])], axis=1)


def dem_sampler(frame, bounds, cache):
    """Bilinear lookups into the Copernicus tiles covering the climb, by local metres."""
    lat_a, lon_a = frame.latlon(bounds[0], bounds[1])
    lat_b, lon_b = frame.latlon(bounds[2], bounds[3])
    tiles = {}
    for lat in range(math.floor(lat_a), math.floor(lat_b) + 1):
        for lon in range(math.floor(lon_a), math.floor(lon_b) + 1):
            ns, ew = ("N" if lat >= 0 else "S"), ("E" if lon >= 0 else "W")
            name = f"Copernicus_DSM_COG_10_{ns}{abs(lat):02d}_00_{ew}{abs(lon):03d}_00_DEM"
            path = fetch(DEM.format(n=name), path=cache / "dem" / f"{name}.tif")
            with tifffile.TiffFile(path) as tif:
                tiles[(lat, lon)] = tif.pages[0].asarray().astype(np.float32)

    def sample(x, y):
        lat, lon = frame.latlon(np.asarray(x), np.asarray(y))
        out = np.zeros(np.shape(lat), dtype=np.float64)
        for (tlat, tlon), arr in tiles.items():
            rows, cols = arr.shape
            m = (lat >= tlat) & (lat < tlat + 1) & (lon >= tlon) & (lon < tlon + 1)
            # Pixel centres: row 0 is the tile's north edge.
            r = (tlat + 1 - lat[m]) * rows - 0.5
            c = (lon[m] - tlon) * cols - 0.5
            r0 = np.clip(np.floor(r).astype(int), 0, rows - 2)
            c0 = np.clip(np.floor(c).astype(int), 0, cols - 2)
            fr, fc = np.clip(r - r0, 0, 1), np.clip(c - c0, 0, 1)
            out[m] = (arr[r0, c0] * (1 - fr) * (1 - fc) + arr[r0, c0 + 1] * (1 - fr) * fc
                      + arr[r0 + 1, c0] * fr * (1 - fc) + arr[r0 + 1, c0 + 1] * fr * fc)
        return out

    return sample


def smooth(v, radius):
    k = np.ones(2 * radius + 1) / (2 * radius + 1)
    padded = np.concatenate([np.full(radius, v[0]), v, np.full(radius, v[-1])])
    return np.convolve(padded, k, mode="valid")


def road_profile(raw, published, radius=10, pin=True):
    """The DEM is a surface model (trees, walls), so the road's line takes a lower envelope to strip canopy, is
    smoothed, and is stretched to the climb's published height gain."""
    lo = np.array([raw[max(0, i - 7):i + 8].min() for i in range(len(raw))])
    h = smooth(smooth(lo, radius), radius)
    if not pin:
        return h
    # The foot stays on the ground; the top moves so the gain is the published one.
    a = h[0]
    b = a + published["gainM"]
    t = np.linspace(0, 1, len(h))
    return h + (a - h[0]) * (1 - t) + (b - h[-1]) * t


COVER = [  # class, Overpass filter; later classes paint over earlier ones.
    (1, 'way["natural"~"^(grassland|heath|scrub)$"]'), (1, 'way["landuse"~"^(meadow|grass|farmland)$"]'),
    (2, 'way["landuse"="forest"]'), (2, 'way["natural"="wood"]'),
    (2, 'relation["landuse"="forest"]'), (2, 'relation["natural"="wood"]'),
    (3, 'way["natural"~"^(scree|bare_rock|shingle)$"]'), (3, 'relation["natural"~"^(scree|bare_rock)$"]'),
    (4, 'way["landuse"~"^(residential|commercial|retail)$"]'),
    (5, 'way["natural"~"^(glacier|water)$"]'),
]
CLASS = {"grassland": 1, "heath": 1, "scrub": 1, "meadow": 1, "grass": 1, "farmland": 1, "forest": 2, "wood": 2,
         "scree": 3, "bare_rock": 3, "shingle": 3, "residential": 4, "commercial": 4, "retail": 4, "glacier": 5,
         "water": 5}


def cover_grid(frame, bounds, cache):
    """Land cover per COVER_M cell: 0 unknown, 1 grass, 2 forest, 3 rock/scree, 4 village, 5 water/ice."""
    x0, y0, x1, y1 = bounds
    nx, ny = int((x1 - x0) / COVER_M) + 1, int((y1 - y0) / COVER_M) + 1
    grid = np.zeros((ny, nx), dtype=np.uint8)
    lat_a, lon_a = frame.latlon(x0, y0)
    lat_b, lon_b = frame.latlon(x1, y1)
    bbox = f"({lat_a},{lon_a},{lat_b},{lon_b})"
    body = "".join(f"{f}{bbox};" for _, f in COVER)
    data = overpass(f"[out:json][timeout:180];({body});out body geom;", cache / "cover.json")
    gx = x0 + (np.arange(nx) + 0.5) * COVER_M
    gy = y0 + (np.arange(ny) + 0.5) * COVER_M
    rings = []
    for el in data["elements"]:
        tags = el.get("tags", {})
        cls = max(CLASS.get(tags.get("natural"), 0), CLASS.get(tags.get("landuse"), 0))
        if not cls:
            continue
        if el["type"] == "way" and "geometry" in el:
            rings.append((cls, [frame.xy(p["lat"], p["lon"]) for p in el["geometry"]]))
        elif el["type"] == "relation":
            for m in el.get("members", []):
                if m.get("role") == "outer" and "geometry" in m:
                    rings.append((cls, [frame.xy(p["lat"], p["lon"]) for p in m["geometry"]]))
    for cls, ring in sorted(rings, key=lambda r: r[0]):
        if len(ring) >= 3:
            fill_ring(grid, gx, gy, np.array(ring), cls)
    return grid


def fill_ring(grid, gx, gy, ring, cls):
    """Even-odd scanline fill of one (possibly unclosed) ring."""
    xa, ya = ring[:, 0], ring[:, 1]
    xb, yb = np.roll(xa, -1), np.roll(ya, -1)
    for r in np.nonzero((gy >= ya.min()) & (gy <= ya.max()))[0]:
        y = gy[r]
        crosses = ((ya <= y) & (yb > y)) | ((yb <= y) & (ya > y))
        if not crosses.any():
            continue
        xs = np.sort(xa[crosses] + (y - ya[crosses]) / (yb[crosses] - ya[crosses]) * (xb[crosses] - xa[crosses]))
        for a, b in zip(xs[0::2], xs[1::2]):
            grid[r, (gx >= a) & (gx <= b)] = cls


def pack(arr):
    c = zlib.compressobj(9, zlib.DEFLATED, -15)  # raw deflate, as Foundation's .zlib decompression expects
    return base64.b64encode(c.compress(arr.tobytes()) + c.flush()).decode()


def build(cid, climb, cache_root):
    cache = cache_root / cid
    cache.mkdir(parents=True, exist_ok=True)
    frame = Frame(*climb["start"])
    path, edge_surfaces = road_path(climb, frame, cache)
    line, keep = resample(path), 0
    xs, ys = line[:, 0], line[:, 1]
    bounds = (math.floor((xs.min() - MARGIN_M) / GRID_M) * GRID_M, math.floor((ys.min() - MARGIN_M) / GRID_M) * GRID_M,
              math.ceil((xs.max() + MARGIN_M) / GRID_M) * GRID_M, math.ceil((ys.max() + MARGIN_M) / GRID_M) * GRID_M)
    dem = dem_sampler(frame, bounds, cache_root.parent)
    pub = climb["published"]
    raw = dem(xs, ys)
    if climb.get("trim"):
        # Start where the road starts climbing, as the published climb does, with a short run-in.
        h = smooth(raw, 10)
        first = next(i for i in range(len(h) - 30) if (h[i + 30] - h[i]) / 300 > 0.04)
        keep, top = (0 if climb["trim"] == "top" else max(0, first - 15)), int(np.argmax(h)) + 1
        line, xs, ys, raw = line[keep:top], xs[keep:top], ys[keep:top], raw[keep:top]
        bounds = (math.floor((xs.min() - MARGIN_M) / GRID_M) * GRID_M,
                  math.floor((ys.min() - MARGIN_M) / GRID_M) * GRID_M,
                  math.ceil((xs.max() + MARGIN_M) / GRID_M) * GRID_M, math.ceil((ys.max() + MARGIN_M) / GRID_M) * GRID_M)
    road_h = road_profile(raw, pub, climb.get("smooth", 14), climb.get("pin", True))
    nx, ny = int((bounds[2] - bounds[0]) / GRID_M) + 1, int((bounds[3] - bounds[1]) / GRID_M) + 1
    gx, gy = np.meshgrid(bounds[0] + np.arange(nx) * GRID_M, bounds[1] + np.arange(ny) * GRID_M)
    ground = dem(gx.ravel(), gy.ravel()).reshape(ny, nx)
    # Decimetres, each row delta-coded from its left neighbour so deflate packs it tightly.
    dm = np.round(ground * 10).astype(np.int32)
    delta = np.diff(dm, axis=1, prepend=0).astype("<i2")
    cover = cover_grid(frame, bounds, cache)

    length = (len(line) - 1) * 10.0
    grades = np.diff(road_h) / 10.0
    sim = dict(lengthKm=round(length / 1000, 2), gainM=round(float(road_h[-1] - road_h[0])),
               averagePct=round(float((road_h[-1] - road_h[0]) / length * 100), 2),
               maxPct=round(float(smooth(grades, 5).max()) * 100, 1))  # over ~100 m, as climb databases quote it
    print(f"{cid}: simulated {sim} vs published {pub}")
    doc = dict(
        id=cid, name=climb["name"], side=climb["side"], country=climb["country"], published=pub, simulated=sim,
        origin=dict(lat=climb["start"][0], lon=climb["start"][1]), cobbled=climb.get("cobbled", False),
        surfaces=surface_stretches(path, edge_surfaces, keep),
        road=dict(x=[round(float(v), 1) for v in xs], y=[round(float(v), 1) for v in ys],
                  h=[round(float(v), 2) for v in road_h]),
        grid=dict(minX=bounds[0], minY=bounds[1], step=GRID_M, nx=nx, ny=ny, decimetres=pack(delta)),
        cover=dict(minX=bounds[0], minY=bounds[1], step=COVER_M, nx=int(cover.shape[1]), ny=int(cover.shape[0]),
                   classes=pack(cover)),
        attribution=["Road and land cover © OpenStreetMap contributors, ODbL 1.0",
                     "Elevation: Copernicus GLO-30 DEM © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH "
                     "2014-2018, provided under COPERNICUS by the European Union and ESA"],
    )
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{cid}.json").write_text(json.dumps(doc, separators=(",", ":"), ensure_ascii=False))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--cache", default="/tmp/zephyr-climbs")
    p.add_argument("ids", nargs="*")
    args = p.parse_args()
    for cid in args.ids or CLIMBS:
        build(cid, CLIMBS[cid], pathlib.Path(args.cache) / "osm")
        time.sleep(5)


if __name__ == "__main__":
    main()
