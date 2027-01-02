//! What stands along and across a banked or flowing river (`world::river`): stone revetment at the waterline where
//! the bank is hard, a reed fringe where it's soft, and its locks, sluices and weirs built across the water; reed beds
//! along lake shores, and stones in and beside a flowing beck.

use crate::place::bridges::{beam, in_tile};
use crate::scenery::{place, SceneryKind, TileScenery};
use crate::simd::{v3, V4, M4};
use crate::tiles::TileKey;
use crate::World;
use world::land::Water;
use world::river::{Structure, StructureKind};

/// Revetment and reeds every so many metres along each bank.
const STEP_M: f64 = 4.0;
const STONE: usize = 1;
/// Concrete until the Ronde Hoep's scenery brings timber gates.
const GATE: usize = 0;
/// A lock wall module's length, and a gate leaf's width as modelled (`world/tools/scenery_locks.py`).
const WALL_MODULE: f64 = 5.0;
const GATE_LEAF: f64 = 4.0;
/// How far a shut mitre gate's leaves point upstream from square across the chamber, radians (about 18°).
const MITRE: f64 = 0.32;
/// The lock-keeper's house stands this far back from the chamber's edge, metres, facing it.
const HOUSE_BACK: f64 = 9.0;
/// Lake reeds: one chance in each cell of this grid, metres, out to this far into the water from the shore.
const REED_GRID: f64 = 1.6;
/// A flowing beck's stones: one chance every so many metres along it.
const STONE_STEP: f64 = 2.5;
const REED_DEPTH_M: f64 = 9.0;

/// Hard or soft bank by stretches of a hundred metres or so.
fn hard(x: f64, y: f64) -> bool {
    world::noise::fbm(x / 140.0, y / 140.0, 2, 0xB4_4C) > 0.05
}

fn unit(seed: u64) -> f64 {
    let mut z = seed.wrapping_add(0x9E37_79B9_7F4A_7C15);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    ((z ^ (z >> 31)) >> 11) as f64 / (1u64 << 53) as f64
}

pub fn river_works(key: TileKey, w: &World, out: &mut TileScenery) {
    if key.level > 1 {
        return;
    }
    let (cx, cy) = key.center();
    if key.level == 0 {
        lake_reeds(key, w, out);
    }
    for water in w.waters().0.iter().filter(|w| w.sectioned()) {
        if water.line.is_far(cx, cy, key.size() / 2.0 + water.reach()) {
            continue;
        }
        if key.level == 0 {
            banks(key, w, water, out);
            beck_stones(key, w, water, out);
        }
        for s in &water.extras.structures {
            if s.kind == StructureKind::Lock {
                lock(key, w, water, s, out);
            } else {
                structure(key, water, s, out);
            }
        }
    }
}

/// Stone at the waterline on hard stretches, reeds just above it on soft ones, on every side that has a bank.
fn banks(key: TileKey, w: &World, water: &Water, out: &mut TileScenery) {
    let Some(banks) = water.extras.banks else { return };
    let p = &water.line.points;
    for segment in 0..p.len().saturating_sub(1) {
        let length = (p[segment + 1].x - p[segment].x).hypot(p[segment + 1].y - p[segment].y);
        let count = (length / STEP_M).ceil().max(1.0) as usize;
        let (tx, ty) = water.tangent(segment);
        let lock = water.lock_in(segment);
        for k in 0..count {
            let (t0, t1) = (k as f64 / count as f64, (k + 1) as f64 / count as f64);
            // A lock's island has masonry, not a bank.
            if lock.is_some_and(|l| l.holds((t0 + t1) / 2.0)) {
                continue;
            }
            let section = water.section(segment, (t0 + t1) / 2.0);
            for side in [1.0, -1.0] {
                if !banks.sides.holds(side) {
                    continue;
                }
                let (nx, ny) = (-ty * side, tx * side);
                let at = |t: f64, u: f64| (p[segment].x + (p[segment + 1].x - p[segment].x) * t + nx * u, p[segment].y + (p[segment + 1].y - p[segment].y) * t + ny * u);
                let (mx, my) = at((t0 + t1) / 2.0, section.half);
                if !key.contains(mx, my) || w.map.nearest_road(mx, my).is_some_and(|r| r.roadside_m() < 3.0) {
                    continue;
                }
                if hard(mx, my) {
                    // A sloping face of stone from just under the water to half a metre over it.
                    let (a, b) = (at(t0, section.half + 0.3), at(t1, section.half + 0.3));
                    let top = section.level + 0.5;
                    let t = beam(v3(a.0 as f32, top as f32, -a.1 as f32), v3(b.0 as f32, top as f32, -b.1 as f32), 1.4, 1.1);
                    out.place(SceneryKind::Deck, STONE, t);
                } else {
                    let seed = ((mx * 7.0) as i64 as u64).wrapping_mul(31) ^ ((my * 7.0) as i64 as u64);
                    if unit(seed) < 0.3 {
                        continue;
                    }
                    let u = section.half + 0.4 + unit(seed + 1) * 1.2;
                    let (rx, ry) = at(t0 + (t1 - t0) * unit(seed + 2), u);
                    let h = section.level + (u - section.half) / section.inner() - 0.1;
                    out.place(SceneryKind::Tussock, 0, place(rx, ry, h, (unit(seed + 3) * std::f64::consts::TAU) as f32, (0.8 + unit(seed + 4) * 0.5) as f32));
                }
            }
        }
    }
}

/// Stones along a flowing beck's edges, where the water breaks round them, and the odd one in the stream.
fn beck_stones(key: TileKey, w: &World, water: &Water, out: &mut TileScenery) {
    if water.extras.banks.is_some() || water.extras.flow <= 0.0 || water.canal {
        return;
    }
    let p = &water.line.points;
    for segment in 0..p.len().saturating_sub(1) {
        let length = (p[segment + 1].x - p[segment].x).hypot(p[segment + 1].y - p[segment].y);
        let count = (length / STONE_STEP).ceil().max(1.0) as usize;
        let (tx, ty) = water.tangent(segment);
        for k in 0..count {
            let t = (k as f64 + 0.5) / count as f64;
            let (cx, cy) = (p[segment].x + (p[segment + 1].x - p[segment].x) * t, p[segment].y + (p[segment + 1].y - p[segment].y) * t);
            if !key.contains(cx, cy) {
                continue;
            }
            let section = water.section(segment, t);
            let seed = ((cx * 3.0) as i64 as u64).wrapping_mul(0x51_7C) ^ ((cy * 3.0) as i64 as u64);
            let roll = unit(seed);
            // At an edge, half in the water; or out in the stream where it's narrow enough to be shallow.
            // Boulders sit mostly buried (the model shows about a quarter of its height): bigger ones at the edges.
            let (across, size) = if roll < 0.4 {
                ((section.half - 0.2 + unit(seed + 1) * 0.9) * if roll < 0.2 { 1.0 } else { -1.0 }, 0.3 + unit(seed + 3) * 0.35)
            } else if roll < 0.46 && section.half < 4.0 {
                ((unit(seed + 1) - 0.5) * section.half, 0.2 + unit(seed + 3) * 0.2)
            } else {
                continue;
            };
            let along = (unit(seed + 2) - 0.5) * STONE_STEP;
            let (x, y) = (cx + tx * along - ty * across, cy + ty * along + tx * across);
            if w.map.nearest_road(x, y).is_some_and(|r| r.roadside_m() < 3.0) {
                continue;
            }
            let h = w.map.height(x, y).max(section.level - 0.25);
            out.place(SceneryKind::Rock, (unit(seed + 4) * 3.0) as usize, place(x, y, h, (unit(seed + 5) * std::f64::consts::TAU) as f32, size as f32));
        }
    }
}

/// Reed beds in the shallows along a natural lake's shore, in patches with open shore between.
fn lake_reeds(key: TileKey, w: &World, out: &mut TileScenery) {
    let lakes: Vec<world::land::Lake> = w.waters().1.iter().filter(|l| l.natural).cloned().collect();
    let lakes = lakes.as_slice();
    let (cx, cy) = key.center();
    if world::land::lake_distance(lakes, cx, cy, key.size()) >= key.size() * 0.75 {
        return;
    }
    let cells = (key.size() / REED_GRID) as i64;
    for j in 0..cells {
        for i in 0..cells {
            let seed = (key.x * cells + i) as u64 ^ ((key.y * cells + j) as u64).wrapping_mul(0x9E37);
            let x = key.min_x() + (i as f64 + unit(seed)) * REED_GRID;
            let y = key.min_y() + (j as f64 + unit(seed + 1)) * REED_GRID;
            // Beds a few to twenty metres long, thick at their hearts and thinning out, with open shore between.
            let bed = world::noise::fbm(x / 14.0, y / 14.0, 3, 0x4EED) + 0.3 * world::noise::fbm(x / 70.0, y / 70.0, 2, 0x4EEE);
            let thick = world::swift::smoothstep(0.02, 0.4, bed);
            let out_m = world::land::lake_distance(lakes, x, y, 10.0);
            if !(-REED_DEPTH_M * (0.3 + 0.7 * thick)..1.0).contains(&out_m) || unit(seed + 4) > thick {
                continue;
            }
            let Some(level) = lakes.iter().find(|l| l.shore(x, y, 10.0) > -1.5).map(|l| l.level) else { continue };
            let h = w.map.height(x, y);
            if !(h > level - 0.75 && h < level + 0.15) || w.map.nearest_road(x, y).is_some_and(|r| r.roadside_m() < 4.0) {
                continue;
            }
            out.place(SceneryKind::Tussock, 0, place(x, y, h.max(level - 0.3), (unit(seed + 2) * std::f64::consts::TAU) as f32, (0.5 + thick * 0.6 + unit(seed + 3) * 0.4) as f32));
        }
    }
}

/// A point `along` metres down the line from the structure and `across` metres left of it.
fn spot(water: &Water, s: &Structure, along: f64, across: f64) -> (f64, f64) {
    let p = &water.line.points;
    let segment = (s.at.floor() as usize).min(p.len().saturating_sub(2));
    let t = s.at - segment as f64;
    let (tx, ty) = water.tangent(segment);
    let (x, y) = (p[segment].x + (p[segment + 1].x - p[segment].x) * t, p[segment].y + (p[segment + 1].y - p[segment].y) * t);
    (x + tx * along - ty * across, y + ty * along + tx * across)
}

fn wall(key: TileKey, a: (f64, f64), b: (f64, f64), top: f64, bottom: f64, thick: f64, variant: usize, out: &mut TileScenery) {
    let (pa, pb) = (v3(a.0 as f32, top as f32, -a.1 as f32), v3(b.0 as f32, top as f32, -b.1 as f32));
    if in_tile((pa + pb) / 2.0, key) {
        out.place(SceneryKind::Deck, variant, beam(pa, pb, thick as f32, (top - bottom) as f32));
    }
}

/// A model standing at map `(x, y)`, height `h`, its +x toward map direction `(dx, dy)` and scaled along its axes.
#[allow(clippy::too_many_arguments)]
fn frame(x: f64, y: f64, h: f64, dx: f64, dy: f64, sx: f64, sy: f64, sz: f64) -> M4 {
    let (xa, za) = (v3(dx as f32, 0.0, -dy as f32), v3(dy as f32, 0.0, dx as f32));
    M4::new((xa * sx as f32).extend(0.0), V4::new(0.0, sy as f32, 0.0, 0.0), (za * sz as f32).extend(0.0), V4::new(x as f32, h as f32, -y as f32, 1.0))
}

/// Wall modules from `a` to `b` (map points), their coping at `top`, facing map direction `facing`; `variant` picks
/// each module's kind of coping by its index.
fn lock_wall(key: TileKey, a: (f64, f64), b: (f64, f64), top: f64, facing: (f64, f64), variant: &dyn Fn(usize, usize) -> usize, out: &mut TileScenery) {
    let length = (b.0 - a.0).hypot(b.1 - a.1);
    let count = (length / WALL_MODULE).ceil().max(1.0) as usize;
    let stretch = length / (count as f64 * WALL_MODULE);
    // The modules run along the model's +z, the right of where they face.
    let (rx, ry) = (facing.1, -facing.0);
    let forward = ((b.0 - a.0) * rx + (b.1 - a.1) * ry).signum();
    for k in 0..count {
        let f = (k as f64 + 0.5) / count as f64;
        let (x, y) = (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f);
        if key.contains(x, y) {
            out.place(SceneryKind::LockWall, variant(k, count), frame(x, y, top, facing.0, facing.1, 1.0, 1.0, stretch * forward));
        }
    }
}

/// A small Dutch lock built to its chamber (`world::river_land::LockSpot`): brick chamber walls under a bluestone
/// coping at the upper water's crest, bollards and a ladder on them, head walls where the island meets the open water,
/// a pair of mitre-gate leaves at each end pointing upstream, and the lock-keeper's house on the roomier side.
fn lock(key: TileKey, w: &World, water: &Water, s: &Structure, out: &mut TileScenery) {
    let segment = (s.at.floor() as usize).min(water.levels.len().saturating_sub(2));
    let Some(l) = water.lock_in(segment) else { return };
    let upper = water.levels[segment].max(water.levels[(segment + 1).min(water.levels.len() - 1)]);
    let top = upper + water.extras.banks.map_or(1.0, |b| b.freeboard);
    let (tx, ty) = water.tangent(segment);
    let (nx, ny) = (-ty, tx);
    let reach = l.half_length + world::river_land::LOCK_HEAD;
    for side in [1.0, -1.0] {
        let inward = (-nx * side, -ny * side);
        let wall = |along: f64| spot(water, s, along, side * l.half_width);
        lock_wall(key, wall(-reach), wall(reach), top, inward, &|k, n| if k == n / 2 && side > 0.0 { 2 } else if k % 4 == 1 { 1 } else { 0 }, out);
        // The head walls, from the chamber out under the open water's bank, facing it.
        for end in [-1.0, 1.0] {
            let t = l.at + end * (reach + 0.5) / l.segment_m;
            let open = water.section(segment, t.clamp(0.0, 1.0)).half + 1.0;
            let head = |across: f64| spot(water, s, end * reach, side * across);
            lock_wall(key, head(l.half_width), head(open.max(l.half_width + 1.0)), top, (tx * end, ty * end), &|_, _| 0, out);
        }
        // The gates: each leaf hinged at the wall, reaching to the middle and upstream to meet its pair.
        for gate in [l.upstream, -l.upstream] {
            let (hx, hy) = spot(water, s, gate * l.half_length, side * l.half_width);
            let (ux, uy) = (tx * l.upstream, ty * l.upstream);
            let (dx, dy) = (inward.0 * MITRE.cos() + ux * MITRE.sin(), inward.1 * MITRE.cos() + uy * MITRE.sin());
            if key.contains(hx, hy) {
                let leaf = l.half_width / MITRE.cos() / GATE_LEAF;
                out.place(SceneryKind::LockGate, 0, frame(hx, hy, top, dx, dy, leaf, 1.0, 1.0));
            }
        }
    }
    // The keeper's house where the island has more room from the roads, its long side to the chamber.
    let room = |side: f64| {
        let (x, y) = spot(water, s, 0.0, side * (l.half_width + HOUSE_BACK));
        w.map.nearest_road(x, y).map_or(999.0, |r| r.roadside_m())
    };
    let side = if room(1.0) >= room(-1.0) { 1.0 } else { -1.0 };
    let (x, y) = spot(water, s, 0.0, side * (l.half_width + HOUSE_BACK));
    if key.contains(x, y) && room(side) > 8.0 {
        out.place(SceneryKind::LockHouse, 0, frame(x, y, top, -nx * side, -ny * side, 1.0, 1.0, 1.0));
    }
}

/// A sluice: stone piers at the banks and a gate between; a weir: a stone sill across at the upper level.
fn structure(key: TileKey, water: &Water, s: &Structure, out: &mut TileScenery) {
    let segment = (s.at.floor() as usize).min(water.levels.len().saturating_sub(2));
    let (upper, lower) = (water.levels[segment], water.levels[(segment + 1).min(water.levels.len() - 1)]);
    let section = water.section(segment, s.at - segment as f64);
    let (half, bed) = (section.half + 1.5, section.bed() - 0.5);
    let crest = section.crest_height().unwrap_or(upper.max(lower) + 1.0);
    match s.kind {
        StructureKind::Lock => {}
        StructureKind::Sluice => {
            for side in [1.0, -1.0] {
                wall(key, spot(water, s, -2.0, side * half), spot(water, s, 2.0, side * half), crest, bed, 2.0, STONE, out);
            }
            wall(key, spot(water, s, 0.0, half), spot(water, s, 0.0, -half), upper.max(lower) + 0.6, bed, 0.6, GATE, out);
        }
        StructureKind::Weir => {
            wall(key, spot(water, s, 0.0, half), spot(water, s, 0.0, -half), upper.max(lower) + 0.05, bed, 2.8, STONE, out);
        }
        StructureKind::Pont => {}
    }
}
