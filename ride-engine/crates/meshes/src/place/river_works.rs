//! What stands along and across a banked or flowing river (`world::river`): stone revetment at the waterline where
//! the bank is hard, a reed fringe where it's soft, and its locks, sluices and weirs built across the water.

use crate::place::bridges::{beam, in_tile};
use crate::scenery::{place, SceneryKind, TileScenery};
use crate::simd::v3;
use crate::tiles::TileKey;
use crate::World;
use world::land::Water;
use world::river::{Structure, StructureKind};

/// Revetment and reeds every so many metres along each bank.
const STEP_M: f64 = 4.0;
const STONE: usize = 1;
/// Concrete until the Ronde Hoep's scenery brings timber gates.
const GATE: usize = 0;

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
    for water in w.waters().0.iter().filter(|w| w.sectioned()) {
        if water.line.is_far(cx, cy, key.size() / 2.0 + water.reach()) {
            continue;
        }
        if key.level == 0 {
            banks(key, w, water, out);
        }
        for s in &water.extras.structures {
            structure(key, water, s, out);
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
        for k in 0..count {
            let (t0, t1) = (k as f64 / count as f64, (k + 1) as f64 / count as f64);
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

/// A lock: a stone dam across the river with its chamber through it, gates at either end; a sluice: stone piers at
/// the banks and a gate between; a weir: a stone sill across at the upper level.
fn structure(key: TileKey, water: &Water, s: &Structure, out: &mut TileScenery) {
    let segment = (s.at.floor() as usize).min(water.levels.len().saturating_sub(2));
    let (upper, lower) = (water.levels[segment], water.levels[(segment + 1).min(water.levels.len() - 1)]);
    let section = water.section(segment, s.at - segment as f64);
    let (half, bed) = (section.half + 1.5, section.bed() - 0.5);
    let crest = section.crest_height().unwrap_or(upper.max(lower) + 1.0);
    match s.kind {
        StructureKind::Lock => {
            let [length, width] = s.chamber.unwrap_or([40.0, 7.0]);
            let cw = width / 2.0;
            for side in [1.0, -1.0] {
                // The dam either side of the chamber, then the chamber's walls along it.
                wall(key, spot(water, s, 0.0, side * (cw + 0.6)), spot(water, s, 0.0, side * half), crest, bed, 3.0, STONE, out);
                wall(key, spot(water, s, -length / 2.0, side * (cw + 0.5)), spot(water, s, length / 2.0, side * (cw + 0.5)), crest, bed, 1.0, STONE, out);
            }
            for end in [-length / 2.0, length / 2.0] {
                let top = upper.max(lower) + 0.8;
                wall(key, spot(water, s, end, cw), spot(water, s, end, -cw), top, bed, 0.5, GATE, out);
            }
        }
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
