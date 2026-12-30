//! What each region grows, in its own pattern (app `RegionScenery.swift`): marram on the dunes, reed in the marsh,
//! heather and gorse on the heath, vine rows, hedged fields, scree up the massif. Where each grows is the cover class
//! (`clutter::Ground`), so a baked level scatters the same from its painted cover.
// `!(a < b)` mirrors Swift's guards, which a NaN fails.
#![allow(clippy::neg_cmp_op_on_partial_ord, clippy::nonminimal_bool)]

use crate::place::common::place;
use crate::clutter::Ground;
use crate::place::scenery::{rock_spread_m, CLEAR_M, SHRUBS};
use level::Class as C;
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::simd::PI;
use crate::tiles::TileKey;
use crate::World;
use world::design::Biome;
use world::noise::fbm;

/// Swift's rounded 2π for random turns, kept so the floats match.
#[allow(clippy::approx_constant)]
const FULL_TURN: f64 = 6.28;

/// Which of a region's placements to make: the instances a bake keeps (pools, the odd birch or hedge tree), or the
/// clutter scattered at tile build (tussocks, heather and hedge shrubs, vine rows, scree).
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Want {
    Instances,
    Clutter,
}

/// Where a region's placements go: the clutter skips what the author keeps clear and the junctions' tarmac.
struct Out<'a> {
    want: Want,
    ground: &'a dyn Ground,
    w: &'a World,
    out: &'a mut TileScenery,
}

impl Out<'_> {
    fn place(&mut self, kind: K, variant: usize, transform: crate::simd::M4) {
        let clutter = !matches!(kind, K::Pool | K::Broadleaf);
        if clutter != (self.want == Want::Clutter) {
            return;
        }
        let o = transform.cols[3];
        let (x, y) = (o.x as f64, -o.z as f64);
        if clutter && (self.ground.kept_clear(x, y) || on_a_junction(self.w, x, y)) {
            return;
        }
        self.out.place(kind, variant, transform);
    }
}

/// Inside a junction piece's drivable outline.
fn on_a_junction(w: &World, x: f64, y: f64) -> bool {
    crate::pieces::built(w).iter().any(|b| {
        (b.centre.0 - x).hypot(b.centre.1 - y) < 60.0 && crate::pieces::junction::inside(&b.outline, x, y)
    })
}

/// Each region's own pattern across the tile, near tiles only, from the cover classes and heights `ground` holds.
pub fn regions(key: TileKey, w: &World, ground: &dyn Ground, want: Want, out: &mut TileScenery) {
    let map = &w.map;
    let out = &mut Out { want, ground, w, out };
    let cell = 10.0;
    let count = (key.size() / cell) as i64;
    for j in 0..count {
        for i in 0..count {
            let x = key.min_x() + (i as f64 + 0.5) * cell;
            let y = key.min_y() + (j as f64 + 0.5) * cell;
            let class = ground.class(x, y);
            if !matches!(class, C::VinesX | C::VinesY | C::Dunes | C::Marsh | C::Heath | C::Pasture | C::Alpine)
                || !(map.nearest_road(x, y).map_or(999.0, |r| r.roadside_m()) > 9.0)
            {
                continue;
            }
            let hash = cell_hash(i + key.x * count, j + key.y * count);
            match class {
                C::VinesX | C::VinesY => vines(x, y, class, w, out),
                C::Dunes => tussocks(1, x, y, hash, 3, out),
                C::Marsh => marsh(x, y, hash, out),
                C::Heath => heath(x, y, hash, out),
                C::Pasture => hedged_fields(x, y, hash, out),
                _ => scree(x, y, hash, w, out),
            }
        }
    }
}

/// Whether the generic scatter leaves a spot to `regions`.
pub fn region_claims(w: &World, x: f64, y: f64, h: f64) -> bool {
    let land = w.map.land();
    [Biome::Vineyard, Biome::Dunes, Biome::Marsh, Biome::Heath, Biome::Fields].iter().any(|&b| land.biome(b, x, y) > 0.5)
        && land.forest(x, y, h) < 0.3
}

pub fn cell_hash(i: i64, j: i64) -> u64 {
    let mut h = (i.wrapping_mul(73_856_093) ^ j.wrapping_mul(19_349_663)) as u64;
    h ^= h >> 29;
    h = h.wrapping_mul(0xBF58_476D_1CE4_E5B9);
    h ^= h >> 32;
    h
}

/// Swift's smart shift: past 63 bits it's 0, not undefined.
pub fn unit(hash: u64, k: usize) -> f64 {
    (hash.checked_shr(k as u32 * 8).unwrap_or(0) & 0xFF) as f64 / 255.0
}

// Blocks of 160 by 120 m planted in rows across their slope (the class says which way), headlands between; fallow
// blocks are painted grass.
fn vines(x: f64, y: f64, class: C, w: &World, out: &mut Out) {
    let g = out.ground;
    if !(g.slope(x, y) < 0.3) || !(w.map.nearest_road(x, y).map_or(999.0, |r| r.roadside_m()) > 14.0) {
        return;
    }
    let (bx, by) = ((x / 160.0).floor(), (y / 120.0).floor());
    let (rx, ry) = (x - bx * 160.0, y - by * 120.0);
    if !(rx > 6.0 && rx < 154.0 && ry > 6.0 && ry < 114.0) {
        return;
    }
    let turn = if class == C::VinesX { 0.0 } else { PI / 2.0 };
    out.place(K::VineBlock, 0, place(x, y, g.height(x, y) - 0.15, turn, 1.0));
}

fn tussocks(variant: usize, x: f64, y: f64, hash: u64, count: usize, out: &mut Out) {
    for k in 0..count {
        let px = x + (unit(hash, k) - 0.5) * 9.0;
        let py = y + (unit(hash, k + 4) - 0.5) * 9.0;
        let t = place(px, py, out.ground.height(px, py) - 0.05, (unit(hash, k + 2) * FULL_TURN) as f32, (0.7 + unit(hash, k + 1) * 0.6) as f32);
        out.place(K::Tussock, variant, t);
    }
}

// Pools fringed with reed, reed beds in patches, marsh grass in tussocks everywhere between.
fn marsh(x: f64, y: f64, hash: u64, out: &mut Out) {
    let wet = fbm(x * 0.02, y * 0.02, 2, 59);
    let reeds = fbm(x * 0.012, y * 0.012, 2, 41);
    if wet > 0.56 && unit(hash, 0) < 0.5 {
        let v = (unit(hash, 1) * 2.99) as usize;
        let ground = out.ground.height(x, y);
        out.place(K::Pool, v, place(x, y, ground + 0.02, (unit(hash, 2) * FULL_TURN) as f32, 1.0));
        tussocks(0, x, y, hash >> 3, 3, out);
    } else if reeds > 0.48 || wet > 0.55 {
        tussocks(0, x, y, hash, 6, out);
    } else {
        tussocks(1, x, y, hash, 2, out);
    }
}

// Heather in low mats, gorse bushes and the odd birch.
fn heath(x: f64, y: f64, hash: u64, out: &mut Out) {
    let roll = unit(hash, 0);
    let px = x + (unit(hash, 1) - 0.5) * 8.0;
    let py = y + (unit(hash, 2) - 0.5) * 8.0;
    let ground = out.ground.height(px, py);
    let turn = (unit(hash, 4) * FULL_TURN) as f32;
    if roll < 0.45 {
        let v = (unit(hash, 3) * 2.99) as usize;
        out.place(K::Shrub, v, place(px, py, ground - 0.25, turn, (0.3 + unit(hash, 5) * 0.2) as f32));
    } else if roll < 0.6 {
        let v = (unit(hash, 3) * 2.99) as usize;
        out.place(K::Shrub, v, place(px, py, ground - 0.3, turn, (0.6 + unit(hash, 5) * 0.25) as f32));
    } else if roll < 0.63 {
        out.place(K::Broadleaf, 2, place(px, py, ground - 0.35, turn, (0.55 + unit(hash, 5) * 0.2) as f32));
    }
}

// Fields of 60–110 m hedged round, a tree in the hedge here and there and a gap for the gate.
fn hedged_fields(x: f64, y: f64, hash: u64, out: &mut Out) {
    let (width, depth) = (85.0, 65.0);
    let fx = x / width + fbm(x * 0.004, y * 0.004, 2, 47) * 0.6;
    let fy = y / depth;
    let ex = (fx - fx.round()).abs() * width;
    let ey = (fy - fy.round()).abs() * depth;
    if !(world::swift::smin(ex, ey) < 5.0) {
        return;
    }
    let gate = cell_hash(fx.round() as i64, fy.round() as i64);
    if !(unit(gate, 0) > 0.08) {
        return;
    }
    // Far off, a merged hedge mound is drawn here: no placement.
    for k in 0..3usize {
        let along = k as f64 * 3.3 - 3.3;
        let px = if ex < ey { x - (fx - fx.round()) * width } else { x + along };
        let py = if ex < ey { y + along } else { y - (fy - fy.round()) * depth };
        let ground = out.ground.height(px, py);
        let turn = (unit(hash, k) * FULL_TURN) as f32;
        if k == 1 && unit(hash, 6) < 0.07 {
            let v = (unit(hash, 7) * 2.99) as usize;
            out.place(K::Broadleaf, v, place(px, py, ground - 0.35, turn, (0.9 + unit(hash, 5) * 0.4) as f32));
        } else {
            let v = (k + (unit(hash, 3) * 3.0) as usize) % SHRUBS;
            out.place(K::Shrub, v, place(px, py, ground - 0.3, turn, (0.7 + unit(hash, k + 4) * 0.25) as f32));
        }
    }
}

// Above the woods: scree fans on the steep ground, alpine meadow with the odd boulder between.
fn scree(x: f64, y: f64, hash: u64, w: &World, out: &mut Out) {
    let map = &w.map;
    let slope = out.ground.slope(x, y);
    let fan = fbm(x * 0.01, y * 0.01, 2, 53);
    let stones = if slope > 0.35 && fan > 0.45 { 4 } else if unit(hash, 0) < 0.08 { 1 } else { 0 };
    for k in 0..stones {
        let px = x + (unit(hash, k + 1) - 0.5) * 9.0;
        let py = y + (unit(hash, k + 4) - 0.5) * 9.0;
        let v = (unit(hash, k + 2) * 2.99) as usize;
        let size = if stones == 1 { 1.1 + unit(hash, 7) * 0.6 } else { 0.3 + unit(hash, 7) * 0.35 };
        if !(map.nearest_road(px, py).map_or(f64::INFINITY, |r| r.roadside_m()) - rock_spread_m(v) * size > CLEAR_M) {
            continue;
        }
        out.place(K::Rock, v, place(px, py, out.ground.height(px, py) - 0.2, (unit(hash, k) * FULL_TURN) as f32, size as f32));
    }
}
