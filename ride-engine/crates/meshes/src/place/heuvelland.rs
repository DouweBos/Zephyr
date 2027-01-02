//! Heuvelland's own planting (spec `aeolia-world-design.md`, Heuvelland): hoogstam orchards in rows round their
//! landmark point, and the beeches whose crowns meet over a sunken lane.

use crate::num::{cosd, sind};
use crate::place::common::{drawn_point, place};
use crate::place::scenery::{in_tile, SHRUBS};
use crate::random::SeededRandom;
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::tiles::TileKey;
use crate::World;
use world::landmarks::{Landmark, ORCHARD_M};
use world::road::Road;

/// The broadleaf variants that pin Heuvelland's trees (`render::dressing::trees::PINNED` plus their place among the
/// broadleaves): the hoogstam apple and pear, and the canopy beech.
pub const HOOGSTAM_APPLE: usize = 16 + 10;
pub const HOOGSTAM_PEAR: usize = 16 + 11;
pub const CANOPY_BEECH: usize = 16 + 12;

/// Hoogstam spacing: rows 11 m apart, trees 10 m along them, as grazed high-stem orchards are planted.
const ROW_M: f64 = 11.0;
const ALONG_M: f64 = 10.0;
/// A fruit tree keeps this far from the nearest road's edge, so its crown stays off the verge.
const ROAD_CLEAR_M: f64 = 6.0;

/// An orchard's fruit trees in the tile: rows across a block about 90 by 60 m turned to the landmark's heading, about
/// one in five a pear, the odd gap or young tree, each nudged off the grid; none on a road, in water or on a steep bank.
pub fn orchard(key: TileKey, mark: &Landmark, w: &World, out: &mut TileScenery) {
    let (half_long, half_wide) = (ORCHARD_M * 1.5, ORCHARD_M);
    if !touches(key, mark.x, mark.y, half_long.hypot(half_wide)) {
        return;
    }
    let m = &w.map;
    let (cos, sin) = (mark.heading.cos(), mark.heading.sin());
    let mut rng = SeededRandom::new(seed(mark));
    let rows = (2.0 * half_wide / ROW_M) as i64;
    let trees = (2.0 * half_long / ALONG_M) as i64;
    for row in 0..=rows {
        for along in 0..=trees {
            let (gap, young, pear, yaw, size) =
                (rng.closed(0.0, 1.0) < 0.07, rng.closed(0.0, 1.0) < 0.12, rng.closed(0.0, 1.0) < 0.2, rng.closed(0.0, 6.283), rng.closed(0.88, 1.1));
            let (jx, jy) = (rng.closed(-0.9, 0.9), rng.closed(-0.9, 0.9));
            let u = -half_long + along as f64 * ALONG_M + jx;
            let v = -half_wide + row as f64 * ROW_M + jy;
            let (x, y) = (mark.x + u * cos - v * sin, mark.y + u * sin + v * cos);
            if gap || !in_tile(key, x, y) || m.land().water_level(x, y).is_some() {
                continue;
            }
            if m.nearest_road(x, y).is_some_and(|r| r.distance_m < r.half_width + ROAD_CLEAR_M) {
                continue;
            }
            let h = m.height(x, y);
            let fall = (m.height(x + 3.0, y) - m.height(x - 3.0, y)).hypot(m.height(x, y + 3.0) - m.height(x, y - 3.0)) / 6.0;
            if fall > 0.35 {
                continue;
            }
            let variant = if pear { HOOGSTAM_PEAR } else { HOOGSTAM_APPLE };
            let s = if young { 0.55 } else { size } as f32;
            out.place(K::Broadleaf, variant, place(x, y, h - 0.1, yaw as f32, s));
        }
    }
}

fn seed(mark: &Landmark) -> u64 {
    ((mark.x * 7.0) as i64 as u64).wrapping_mul(0x9E37_79B9).wrapping_add((mark.y * 13.0) as i64 as u64) ^ 0x0C4A_8D
}

/// Whether a circle round a point reaches into the tile.
fn touches(key: TileKey, x: f64, y: f64, r: f64) -> bool {
    x + r >= key.min_x() && x - r < key.min_x() + key.size() && y + r >= key.min_y() && y - r < key.min_y() + key.size()
}

/// How far apart the canopy's trees stand along each bank of a sunken lane, metres.
const CANOPY_STEP_M: f64 = 7.0;

/// A sunken lane's canopy: beeches on both bank tops, their crowns turned in over the lane so they meet overhead,
/// now and then an oak or lime among them, and hazel on the banks' faces; none within 30 m of a junction.
pub fn sunken_canopy(road: &Road, key: TileKey, w: &World, out: &mut TileScenery) {
    let m = &w.map;
    for stretch in road.surfaces.iter().filter(|s| s.sunken) {
        for metres in crate::num::stride_to(stretch.start_m + 6.0, stretch.end_m - 6.0, CANOPY_STEP_M) {
            let p = drawn_point(road, metres);
            if w.map.junctions.iter().any(|j| (j.x - p.x).hypot(j.y - p.y) < 30.0) {
                continue;
            }
            let right = (sind(p.heading), -cosd(p.heading));
            for side in [1.0, -1.0] {
                let mut rng = SeededRandom::new(((metres * 10.0) as u64).wrapping_mul(0x2545_F491) ^ (road.id as u64) << 20 ^ if side > 0.0 { 0x51 } else { 0xA3 });
                let (pick, along, out_m, size) = (rng.closed(0.0, 1.0), rng.closed(-2.5, 2.5), rng.closed(6.6, 8.2), rng.closed(0.6, 0.85));
                let fwd = (cosd(p.heading), sind(p.heading));
                let at = |o: f64| (p.x + right.0 * o * side + fwd.0 * along, p.y + right.1 * o * side + fwd.1 * along);
                let (x, y) = at(road.half_width + out_m);
                if in_tile(key, x, y) {
                    // The canopy beech's long limbs reach along its +x: turned to face the lane from this bank.
                    let toward = (-right.1 * side).atan2(-right.0 * side) as f32;
                    let (kind, variant, s) = if pick < 0.72 { (K::Broadleaf, CANOPY_BEECH, size) } else { (K::Broadleaf, (pick * 97.0) as usize % 3, size as f64 * 1.3) };
                    out.place(kind, variant, place(x, y, m.height(x, y) - 0.2, toward + rng.closed(-0.35, 0.35) as f32, s as f32));
                }
                let (hx, hy) = at(road.half_width + 2.2);
                if rng.closed(0.0, 1.0) < 0.45 && in_tile(key, hx, hy) {
                    out.place(K::Shrub, (metres as usize) % SHRUBS, place(hx, hy, m.height(hx, hy) - 0.3, rng.closed(0.0, 6.28) as f32, rng.closed(0.5, 0.75) as f32));
                }
            }
        }
    }
}
