//! The harbours' and the sea's placements in a tile: boats moored along each harbour's quays with crates, nets and
//! pots behind them and buoys before, its lights, each boat lane's stretch through the tile, sails out at sea, and the
//! haunts the birds keep. The life in `render` moves the boats and birds; these say only where.

use crate::place::common::place;
use crate::place::scenery::in_tile;
use crate::place::sea::{hash, open, sea, Lane, LaneClass, CLEAR_M};
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::simd::{M4, PI, V4};
use crate::tiles::TileKey;
use crate::World;
use std::sync::Arc;
use world::design::{Biome, TownKind};
use world::land::SEA_LEVEL;
use world::landmarks::LandmarkKind;
use world::world_map::BASIN_RADIUS_M;

/// A quay's paving stands this far over the piece's origin (`world/tools/scenery_props.py` `quay`).
const QUAY_TOP_M: f64 = 1.45;
/// Moored boats keep this far apart, and from the design's own.
pub const MOORED_GAP_M: f64 = 12.0;
/// Out at sea a yacht now and then in each 1 km square.
const SAIL_CELL_M: f64 = 1000.0;
const SAIL_SHARE: f64 = 0.16;

/// The birds' haunts by `Birds` variant.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Haunt {
    HarbourGulls,
    CoastGulls,
    Gannets,
    Finches,
    Ducks,
    Swans,
    Geese,
    Buzzards,
}

/// A boat moored at a quay: where (map metres), the quay's seaward heading, and a fishing boat (0) or yacht (1).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Moored {
    pub x: f64,
    pub y: f64,
    pub seaward: f64,
    pub variant: usize,
    /// The quay's paving behind it, and its height.
    pub quay: (f64, f64, f64),
}

/// Every harbour town's quay pieces as the tiles place them: map x, y, height and seaward heading.
fn quays(w: &World) -> Arc<Vec<(f64, f64, f64, f64)>> {
    w.memo("harbour quays", |w| {
        let mut quays = Vec::new();
        for town in crate::place::town::settlements(w).iter().filter(|t| t.kind == TownKind::Harbour && t.core_m > 0.0) {
            let reach = town.spread_m.max(BASIN_RADIUS_M) + 30.0;
            let (x0, x1) = (((town.x - reach) / 256.0).floor() as i64, ((town.x + reach) / 256.0).floor() as i64);
            let (y0, y1) = (((town.y - reach) / 256.0).floor() as i64, ((town.y + reach) / 256.0).floor() as i64);
            for tx in x0..=x1 {
                for ty in y0..=y1 {
                    let mut out = TileScenery::default();
                    crate::place::quays::quays(TileKey::new(0, tx, ty), w, &mut out);
                    for q in out.instances.iter().filter(|i| i.kind == K::Quay) {
                        let o = q.transform.cols[3];
                        let x = q.transform.cols[0];
                        let pos = (o.x as f64, -o.z as f64, o.y as f64);
                        if !quays.iter().any(|p: &(f64, f64, f64, f64)| (p.0 - pos.0).abs() < 0.01 && (p.1 - pos.1).abs() < 0.01) {
                            quays.push((pos.0, pos.1, pos.2, (-x.z as f64).atan2(x.x as f64)));
                        }
                    }
                }
            }
        }
        quays.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.total_cmp(&b.1)));
        quays
    })
}

/// The quay paving's height where a quay is within a few metres.
fn quay_top(w: &World, x: f64, y: f64) -> Option<f64> {
    quays(w).iter().filter(|q| (q.0 - x).hypot(q.1 - y) < 8.0).map(|q| q.2 + QUAY_TOP_M).reduce(f64::max)
}

/// The boats moored along the harbour towns' quays.
pub fn moored(w: &World) -> Arc<Vec<Moored>> {
    w.memo("moored", |w| {
        let quays = quays(w);
        let theirs: Vec<(f64, f64)> =
            w.landmarks().iter().filter(|m| m.kind == LandmarkKind::Boat).map(|m| (m.x, m.y)).collect();
        let mut out: Vec<Moored> = Vec::new();
        for &(qx, qy, qh, seaward) in quays.iter() {
            if hash(&[(qx * 10.0) as i64, (qy * 10.0) as i64, 11]) > 0.28 {
                continue;
            }
            let (cx, cy) = (qx + seaward.cos() * 3.4, qy + seaward.sin() * 3.4);
            let along = (seaward + PI as f64 / 2.0).sin_cos();
            let afloat = [-4.5, 0.0, 4.5].iter().all(|d| {
                let (px, py) = (cx + along.1 * d, cy + along.0 * d);
                w.map.terrain(px, py) < SEA_LEVEL - 1.2 && w.map.terrain(px + seaward.cos() * 2.0, py + seaward.sin() * 2.0) < -1.2
            });
            let clear = out.iter().all(|m| (m.x - cx).hypot(m.y - cy) >= MOORED_GAP_M)
                && theirs.iter().all(|t| (t.0 - cx).hypot(t.1 - cy) >= MOORED_GAP_M + 3.0);
            if afloat && clear {
                let variant = usize::from(hash(&[(qx * 10.0) as i64, (qy * 10.0) as i64, 12]) < 0.4);
                let back = (qx - seaward.cos() * 2.6, qy - seaward.sin() * 2.6, qh + QUAY_TOP_M);
                out.push(Moored { x: cx, y: cy, seaward, variant, quay: back });
            }
        }
        out
    })
}

/// Moored boats, quay props, mooring and channel buoys and the harbour lights in a near tile.
pub fn harbour(key: TileKey, w: &World, out: &mut TileScenery) {
    for m in moored(w).iter() {
        if in_tile(key, m.x, m.y) {
            // The app's boats lie along +x: alongside the quay, bow one way or the other.
            let bow = if hash(&[(m.x * 10.0) as i64, 13]) < 0.5 { 1.0 } else { -1.0 };
            out.place(K::Boat, m.variant, place(m.x, m.y, SEA_LEVEL, (m.seaward + bow * PI as f64 / 2.0) as f32, 1.0));
        }
        let (px, py, ph) = m.quay;
        let pick = hash(&[(px * 10.0) as i64, (py * 10.0) as i64, 14]);
        let road_clear = w.map.nearest_road(px, py).is_none_or(|r| r.distance_m - r.half_width > 1.2);
        if in_tile(key, px, py) && pick < 0.7 && road_clear {
            out.place(K::HarbourProp, (pick / 0.7 * 3.0) as usize % 3, place(px, py, ph, (m.seaward + pick * 9.0) as f32, 1.0));
        }
        // A mooring buoy off some of the boats.
        let (bx, by) = (m.x + m.seaward.cos() * 16.0, m.y + m.seaward.sin() * 16.0);
        if in_tile(key, bx, by) && pick > 0.6 && w.map.terrain(bx, by) < -2.0 {
            out.place(K::HarbourProp, 3, place(bx, by, SEA_LEVEL, 0.0, 1.0));
        }
    }
    railings(key, w, out);
    let s = sea(w);
    for h in &s.harbours {
        if let Some(shores) = h.mouth {
            for (k, (x, y)) in shores.iter().enumerate() {
                if in_tile(key, *x, *y) {
                    let ground = quay_top(w, *x, *y).unwrap_or(w.map.height(*x, *y) - 0.3);
                    out.place(K::HarbourLight, 0, place(*x, *y, ground, k as f32 * 2.1, 1.0));
                }
            }
        }
        // Channel buoys either side of the trunk where it leaves the mouth: red to port coming in.
        if let Some((p, d)) = along_trunk(&h.trunk, 380.0) {
            for (side, variant) in [(1.0, 4), (-1.0, 5)] {
                let (x, y) = (p.0 + d.1 * side * 48.0, p.1 - d.0 * side * 48.0);
                if in_tile(key, x, y) && w.map.terrain(x, y) < -2.0 {
                    out.place(K::HarbourProp, variant, place(x, y, SEA_LEVEL, 0.0, 1.0));
                }
            }
        }
    }
}

/// The promenade railing along a street's quay: two 3 m pieces on each plain length's paving behind the coping, left
/// open at the bollards, ladders and moored boats.
fn railings(key: TileKey, w: &World, out: &mut TileScenery) {
    let mut pieces = TileScenery::default();
    crate::place::quays::street_quays(key, w, &mut pieces);
    let moored = moored(w);
    for q in pieces.instances.iter().filter(|i| i.kind == K::Quay && i.variant == 0) {
        let (o, x) = (q.transform.cols[3], q.transform.cols[0]);
        let (qx, qy, top) = (o.x as f64, -o.z as f64, o.y as f64 + QUAY_TOP_M);
        let seaward = (-x.z as f64).atan2(x.x as f64);
        if moored.iter().any(|m| (m.x - qx).hypot(m.y - qy) < 9.0) {
            continue;
        }
        let (sea, along) = ((seaward.cos(), seaward.sin()), (-seaward.sin(), seaward.cos()));
        for d in [-1.5, 1.5] {
            let (rx, ry) = (qx - sea.0 * 1.1 + along.0 * d, qy - sea.1 * 1.1 + along.1 * d);
            out.place(K::HarbourProp, crate::place::seafront::RAILING, place(rx, ry, top, (seaward - PI as f64 / 2.0) as f32, 1.0));
        }
    }
}

/// The point `metres` along a polyline and its direction there.
fn along_trunk(points: &[(f64, f64)], metres: f64) -> Option<((f64, f64), (f64, f64))> {
    let mut left = metres;
    for p in points.windows(2) {
        let len = (p[1].0 - p[0].0).hypot(p[1].1 - p[0].1);
        if left <= len && len > 0.0 {
            let d = ((p[1].0 - p[0].0) / len, (p[1].1 - p[0].1) / len);
            return Some(((p[0].0 + d.0 * left, p[0].1 + d.1 * left), d));
        }
        left -= len;
    }
    None
}

/// The lanes, sails and haunts in a tile out to level 2 (haunts only near).
pub fn sea_life(key: TileKey, w: &World, out: &mut TileScenery) {
    if key.level > 2 {
        return;
    }
    let s = sea(w);
    for lane in &s.lanes {
        lane_stretches(key, lane, out);
    }
    sails(key, w, &s.lanes, out);
    if key.level <= 1 {
        haunts(key, w, out);
    }
}

/// Each piece of the lane inside the tile, as a `SeaLane`: from its start (origin) along its run (x), metres along
/// the lane, its length and speed (y), seconds at sea, at the berth and into its round at time 0 (z). The variant's
/// low bits are the boat, 4 marks the lane's berth in this tile and 8 its far end.
fn lane_stretches(key: TileKey, lane: &Lane, out: &mut TileScenery) {
    let (x0, y0, x1, y1) = (key.min_x(), key.min_y(), key.min_x() + key.size(), key.min_y() + key.size());
    let (speed, at_sea, moored) = lane.class.timing();
    let total = lane.length();
    let class = match lane.class {
        LaneClass::Fishing => 0,
        LaneClass::Yacht => 1,
        LaneClass::Ferry => 2,
    };
    for (i, p) in lane.points.windows(2).enumerate() {
        let (a, b) = (p[0], p[1]);
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        // Liang-Barsky: the share of the run inside the tile.
        let (mut t0, mut t1) = (0.0f64, 1.0f64);
        for (q, r) in [(-dx, a.0 - x0), (dx, x1 - a.0), (-dy, a.1 - y0), (dy, y1 - a.1)] {
            if q == 0.0 {
                if r < 0.0 {
                    t0 = 2.0;
                }
            } else {
                let t = r / q;
                if q < 0.0 { t0 = t0.max(t) } else { t1 = t1.min(t) }
            }
        }
        if t0 >= t1 {
            continue;
        }
        let len = dx.hypot(dy);
        let start = (a.0 + dx * t0, a.1 + dy * t0);
        let s0 = lane.along[i] + len * t0;
        let mut variant = class;
        if i == 0 && t0 == 0.0 {
            variant |= 4;
        }
        if i + 2 == lane.points.len() && t1 == 1.0 {
            variant |= 8;
        }
        let run = (t1 - t0) as f32;
        let mut m = M4::IDENTITY;
        m.cols[0] = V4::new(dx as f32 * run, 0.0, -dy as f32 * run, 0.0);
        m.cols[1] = V4::new(s0 as f32, total as f32, speed as f32, 0.0);
        m.cols[2] = V4::new(at_sea as f32, moored as f32, lane.phase_s as f32, 0.0);
        m.cols[3] = V4::new(start.0 as f32, SEA_LEVEL as f32, -start.1 as f32, 1.0);
        out.place(K::SeaLane, variant, m);
    }
}

/// Whether a point is this far from every lane.
pub fn off_lanes(lanes: &[Lane], x: f64, y: f64, gap: f64) -> bool {
    lanes.iter().all(|l| {
        l.points.windows(2).all(|p| {
            let (a, b) = (p[0], p[1]);
            let (dx, dy) = (b.0 - a.0, b.1 - a.1);
            let t = (((x - a.0) * dx + (y - a.1) * dy) / (dx * dx + dy * dy).max(1e-9)).clamp(0.0, 1.0);
            (a.0 + dx * t - x).hypot(a.1 + dy * t - y) >= gap
        })
    })
}

/// Yachts sailing their circles out at sea: a few 1 km squares in each hold one, on open water and off the lanes.
pub fn sail_spots(w: &World, lanes: &[Lane], cx: i64, cy: i64) -> Option<(f64, f64, f64)> {
    if hash(&[cx, cy, 21]) > SAIL_SHARE {
        return None;
    }
    let x = (cx as f64 + 0.15 + 0.7 * hash(&[cx, cy, 22])) * SAIL_CELL_M;
    let y = (cy as f64 + 0.15 + 0.7 * hash(&[cx, cy, 23])) * SAIL_CELL_M;
    let heading = hash(&[cx, cy, 24]) * 2.0 * PI as f64;
    let (ox, oy) = world::life::sailing_centre(x, y, heading);
    let ok = world::life::open_water(ox, oy, &w.map)
        && w.map.land().inland(ox, oy) < -(world::life::SAILING_RADIUS_M + 60.0)
        && off_lanes(lanes, ox, oy, world::life::SAILING_RADIUS_M + 60.0);
    ok.then_some((x, y, heading))
}

fn sails(key: TileKey, w: &World, lanes: &[Lane], out: &mut TileScenery) {
    let cells = |lo: f64, size: f64| ((lo / SAIL_CELL_M).floor() as i64)..=(((lo + size) / SAIL_CELL_M).floor() as i64);
    for cx in cells(key.min_x(), key.size()) {
        for cy in cells(key.min_y(), key.size()) {
            if let Some((x, y, heading)) = sail_spots(w, lanes, cx, cy).filter(|s| in_tile(key, s.0, s.1)) {
                let variant = 3 + (hash(&[cx, cy, 25]) * 3.0) as usize % 3;
                out.place(K::Sailboat, variant, place(x, y, SEA_LEVEL, (heading - PI as f64 / 2.0) as f32, 1.0));
            }
        }
    }
}

/// A haunt: its centre (map metres and height), how wide the birds range and how many.
fn haunt(out: &mut TileScenery, kind: Haunt, x: f64, y: f64, h: f64, radius: f32, count: u32, seed: f64) {
    let mut m = place(x, y, h, 0.0, 1.0);
    m.cols[0] = V4::new(radius, count as f32, seed as f32, 0.0);
    out.place(K::Birds, kind as usize, m);
}

/// The haunts in a near tile, each found by where it is so any tile finds the same ones.
pub fn haunts(key: TileKey, w: &World, out: &mut TileScenery) {
    let map = &w.map;
    let land = map.land();
    let (tx, ty) = (key.x, key.y);
    for h in &sea(w).harbours {
        let (x, y) = ((h.town.0 + h.berth.0) / 2.0, (h.town.1 + h.berth.1) / 2.0);
        if in_tile(key, x, y) {
            haunt(out, Haunt::HarbourGulls, x, y, SEA_LEVEL + 12.0, 80.0, 14, hash(&[tx, ty, 1]));
        }
    }
    // A 4 by 4 look over the tile for a low shore, a cliff top, open country or high ground.
    let samples: Vec<(f64, f64)> = (0..16)
        .map(|k| (key.min_x() + (k % 4) as f64 * 64.0 + 32.0, key.min_y() + (k / 4) as f64 * 64.0 + 32.0))
        .collect();
    let roll = |salt: i64| hash(&[tx, ty, salt]);
    let shore = samples.iter().find(|p| (-30.0..10.0).contains(&land.inland(p.0, p.1)) && map.terrain(p.0, p.1) < 8.0);
    if let (true, Some(&(x, y))) = (roll(2) < 0.45, shore) {
        haunt(out, Haunt::CoastGulls, x, y, SEA_LEVEL + 9.0, 45.0, 5, roll(3));
    }
    if roll(4) < 0.7 {
        let cliff = samples.iter().find_map(|p| {
            let top = map.terrain(p.0, p.1);
            if top < 25.0 {
                return None;
            }
            (0..8).find_map(|k| {
                let a = k as f64 * PI as f64 / 4.0;
                let q = (p.0 + a.cos() * 70.0, p.1 + a.sin() * 70.0);
                (land.inland(q.0, q.1) < -10.0).then_some((q, top))
            })
        });
        if let Some(((x, y), top)) = cliff {
            haunt(out, Haunt::Gannets, x, y, SEA_LEVEL + top * 0.6, 90.0, 9, roll(5));
        }
    }
    let (cx, cy) = key.center();
    let ground = map.terrain(cx, cy);
    let open_country = [Biome::Polder, Biome::Meadow, Biome::Fields, Biome::Heath, Biome::Forest, Biome::Vineyard]
        .iter()
        .map(|b| land.biome(*b, cx, cy))
        .sum::<f64>();
    if roll(6) < 0.24 && land.inland(cx, cy) > 80.0 && (2.0..220.0).contains(&ground) && open_country > 0.6 {
        let (x, y) = samples[(roll(7) * 16.0) as usize % 16];
        haunt(out, Haunt::Finches, x, y, map.terrain(x, y) + 6.0, 38.0, 22, roll(8));
    }
    if roll(9) < 0.2 && ground > 220.0 {
        haunt(out, Haunt::Buzzards, cx, cy, ground + 70.0, 50.0, 2, roll(10));
    }
    // Skeins of geese, on a 1.5 km grid over open country.
    let g = 1500.0;
    let (gx, gy) = ((cx / g).floor() as i64, (cy / g).floor() as i64);
    let (x, y) = ((gx as f64 + 0.5) * g, (gy as f64 + 0.5) * g);
    if in_tile(key, x, y) && hash(&[gx, gy, 31]) < 0.4 && land.inland(x, y) > 200.0 {
        haunt(out, Haunt::Geese, x, y, map.terrain(x, y).max(0.0) + 110.0, 1100.0, 9, hash(&[gx, gy, 32]));
    }
    lake_birds(key, w, out);
}

/// Ducks and swans on the lakes, well inside the shore on a 60 m grid.
fn lake_birds(key: TileKey, w: &World, out: &mut TileScenery) {
    let step = 60.0;
    for lake in &w.map.land().lakes {
        let shape = &lake.shape;
        if shape.max_x < key.min_x() || shape.min_x > key.min_x() + key.size() || shape.max_y < key.min_y() || shape.min_y > key.min_y() + key.size() {
            continue;
        }
        let i0 = (key.min_x() / step).ceil() as i64;
        let j0 = (key.min_y() / step).ceil() as i64;
        let n = (key.size() / step) as i64;
        for i in i0..i0 + n {
            for j in j0..j0 + n {
                let (x, y) = (i as f64 * step, j as f64 * step);
                let pick = hash(&[i, j, 41]);
                if pick > 0.11 || !in_tile(key, x, y) || shape.signed_distance(x, y).0 < 30.0 || w.map.terrain(x, y) > lake.level - 0.8 {
                    continue;
                }
                let (kind, count) = if pick < 0.08 { (Haunt::Ducks, 5) } else { (Haunt::Swans, 2) };
                haunt(out, kind, x, y, lake.level, 14.0, count, hash(&[i, j, 42]));
            }
        }
    }
}

/// Whether a spot is on open water this clear of land: for tests.
pub fn afloat(w: &World, x: f64, y: f64) -> bool {
    open(w, x, y, CLEAR_M - 1.0)
}
