//! The harbour towns' quays (app `QuayScenery.swift`): a stone wall where the land meets the sea inside the town, so
//! the boats tie up at a quay instead of a beach.
// `!(a < b)` mirrors Swift's guards, which a NaN fails.
#![allow(clippy::neg_cmp_op_on_partial_ord, clippy::nonminimal_bool)]

use crate::place::common::{place, point};
use crate::place::scenery::in_tile;
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::tiles::TileKey;
use crate::World;
use world::design::TownKind;
use world::land::SEA_LEVEL;
use world::swift::{smax, smin};
use world::world_map::{BASIN_RADIUS_M, QUAY_WIDTH_M};

/// Quay walls inside each harbour town: along its streets where the basin comes to them, and on the old shore.
pub fn quays(key: TileKey, w: &World, out: &mut TileScenery) {
    street_quays(key, w, out);
    let (shore, step) = (SEA_LEVEL + 0.3, 5.0);
    for town in crate::place::town::settlements(w).iter().filter(|t| t.kind == TownKind::Harbour && t.core_m > 0.0) {
        let reach = smax(town.spread_m, BASIN_RADIUS_M);
        let (min_x, max_x) = (smax(key.min_x(), town.x - reach), smin(key.min_x() + key.size(), town.x + reach));
        let (min_y, max_y) = (smax(key.min_y(), town.y - reach), smin(key.min_y() + key.size(), town.y + reach));
        if !(min_x < max_x && min_y < max_y) {
            continue;
        }
        let mut y = (min_y / step).floor() * step;
        while y < max_y {
            let mut x = (min_x / step).floor() * step;
            while x < max_x {
                let here = x;
                x += step;
                quay_at(here, y, town.x, town.y, reach, (min_x, min_y), shore, step, w, out);
            }
            y += step;
        }
    }
}

/// One shore point's wall, if it's the last dry point before the water with land behind and sea before.
#[allow(clippy::too_many_arguments)]
fn quay_at(x: f64, y: f64, tx: f64, ty: f64, reach: f64, min: (f64, f64), shore: f64, step: f64, w: &World, out: &mut TileScenery) {
    let map = &w.map;
    if !(x >= min.0 && y >= min.1 && (x - tx).hypot(y - ty) < reach) {
        return;
    }
    let h = map.height(x, y);
    let dirs = [(step, 0.0), (-step, 0.0), (0.0, step), (0.0, -step)];
    if !(h >= shore) || !dirs.iter().any(|d| map.height(x + d.0, y + d.1) < shore) {
        return;
    }
    let gx = map.height(x + 2.0, y) - map.height(x - 2.0, y);
    let gy = map.height(x, y + 2.0) - map.height(x, y - 2.0);
    // A street's own quay is laid along it (street_quays).
    if !(gx.hypot(gy) > 0.01)
        || w.near_landmark(x, y)
        || !map.nearest_road(x, y).is_none_or(|r| r.distance_m - r.half_width > QUAY_WIDTH_M + 8.0)
    {
        return;
    }
    let seaward = (-gy).atan2(-gx) as f32;
    let sea = (-gx / gx.hypot(gy), -gy / gx.hypot(gy));
    // Only a wall with land behind it and sea before it stands, and only on a low shore.
    let behind = map.height(x - sea.0 * 3.0, y - sea.1 * 3.0);
    if !(behind > map.height(x + sea.0 * 3.0, y + sea.1 * 3.0) && behind < 2.5) {
        return;
    }
    let variant = ((x * 0.2 + y * 0.6).abs() % 7.0) as i64 as usize % 3;
    out.place(K::Quay, variant, place(x, y, SEA_LEVEL, seaward, 1.0));
}

/// Where a harbour's basin comes to a street, a wall runs along it the quay's width out.
pub(super) fn street_quays(key: TileKey, w: &World, out: &mut TileScenery) {
    let map = &w.map;
    let settlements = crate::place::town::settlements(w);
    let towns: Vec<_> = settlements.iter().filter(|t| t.kind == TownKind::Harbour && t.core_m > 0.0).collect();
    let (reach, step) = (BASIN_RADIUS_M, 6.2);
    let (cx, cy) = key.center();
    for road in map.roads.iter().filter(|r| !map.decks.contains_key(&r.id)) {
        if !road.samples.iter().any(|s| towns.iter().any(|t| (t.x - s.x).hypot(t.y - s.y) < reach)) {
            continue;
        }
        let mut metres = 0.0;
        while metres < road.length_m() {
            let here = metres;
            metres += step;
            let p = point(road, here);
            if !((p.x - cx).abs() < key.size() / 2.0 + 20.0 && (p.y - cy).abs() < key.size() / 2.0 + 20.0)
                || !towns.iter().any(|t| (t.x - p.x).hypot(t.y - p.y) < reach)
            {
                continue;
            }
            let edge = road.half_width_at(here) + QUAY_WIDTH_M;
            for side in [1.0, -1.0] {
                let right = (crate::num::sind(p.heading) * side, -crate::num::cosd(p.heading) * side);
                let at = |d: f64| (p.x + right.0 * d, p.y + right.1 * d);
                let (face, dry, deep) = (at(edge + 3.0), at(edge - 2.0), at(edge + 6.0));
                if !in_tile(key, face.0, face.1)
                    || map.nearest_road(face.0, face.1).map(|r| r.road) != Some(road.id)
                    || !(map.height(dry.0, dry.1) > SEA_LEVEL + 0.8)
                    || !(map.height(deep.0, deep.1) < SEA_LEVEL - 2.0)
                    || w.near_landmark(face.0, face.1)
                {
                    continue;
                }
                let variant = (((here / step) as i64 * 5 + if side > 0.0 { 1 } else { 0 }) % 7 % 3) as usize;
                let land = map.height(dry.0, dry.1);
                out.place(K::Quay, variant, place(face.0, face.1, land - 1.25, right.1.atan2(right.0) as f32, 1.0));
            }
        }
    }
}
