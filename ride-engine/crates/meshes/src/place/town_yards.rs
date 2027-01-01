//! The yards round the towns' houses (spec `zephyr-world.md`): each garden's wall, hedge or fence and its apple tree,
//! the limes round each church green, and the farmsteads out along the roads.
// `!(a < b)` so a NaN fails, as the other placements guard.
#![allow(clippy::neg_cmp_op_on_partial_ord)]

use super::town_plan::{buildable, frame, Footprint, Plan, Side, APPLE, FENCE, FENCE_M, GARDEN_M, LIME, WALL_M};
use crate::place::region::{cell_hash, unit};
use crate::place::scenery::slope_at;
use crate::place::town::{Settlement, HOUSE_STYLES};
use crate::scenery::SceneryKind as K;
use crate::World;
use world::design::{TownKind, TownStyle};
use world::landmarks::LandmarkKind;
use world::road::Road;

/// Each house's garden behind it: walled, hedged or fenced along its back by the street (a run's material picked per
/// plot), and an apple tree in some.
pub(super) fn boundaries(s: &Side, w: &World, plan: &mut Plan) {
    let map = &w.map;
    let (road, side) = (s.road, s.side);
    for (n, &(from, to, back)) in s.rows.iter().flatten().enumerate() {
        let hash = cell_hash(road.id as i64 * 613 + if side > 0.0 { 0 } else { 3 }, (from * 10.0) as i64 + n as i64);
        let line = back + GARDEN_M - 0.6;
        let material = unit(hash, 0);
        let mut along = from;
        while along < to - 0.5 {
            let f = frame(road, along);
            let (x, y) = f.at(line, side);
            let open = map.nearest_road(x, y).is_none_or(|r| r.distance_m > r.half_width + 2.0) && !plan.occupied(x, y, 0.8);
            let step = if material < 0.35 {
                if open && along + WALL_M / 2.0 < to + 1.0 {
                    let (cx, cy) = frame(road, along + WALL_M / 2.0).at(line, side);
                    plan.lot(K::StoneWall, 0, cx, cy, map.height(cx, cy), f.heading as f32, 1.0);
                }
                WALL_M
            } else if material < 0.7 {
                if open {
                    plan.lot(K::Shrub, (hash % 3) as usize, x, y, map.height(x, y) - 0.3, (along * 1.7) as f32, 0.75);
                }
                2.6
            } else {
                if open {
                    let (cx, cy) = frame(road, along + FENCE_M / 2.0).at(line, side);
                    plan.lot(K::Parapet, FENCE, cx, cy, map.height(cx, cy), f.heading as f32, 1.0);
                }
                FENCE_M
            };
            along += step;
        }
        if unit(hash, 1) < 0.4 {
            let (x, y) = frame(road, (from + to) / 2.0 + (unit(hash, 2) - 0.5) * (to - from) * 0.5).at(back + GARDEN_M * 0.5, side);
            if !plan.occupied(x, y, 2.5) && map.nearest_road(x, y).is_none_or(|r| r.distance_m > r.half_width + 4.0) {
                plan.lot(K::Broadleaf, APPLE, x, y, map.height(x, y) - 0.2, (unit(hash, 3) * std::f64::consts::TAU) as f32, (0.8 + unit(hash, 4) * 0.3) as f32);
            }
        }
    }
}

/// Limes round each church, chapel and market hall in a town's core: a green where the town gathers.
pub(super) fn green(town: &Settlement, w: &World, plan: &mut Plan) {
    let map = &w.map;
    for mark in w.landmarks().iter() {
        if !matches!(mark.kind, LandmarkKind::Belfry | LandmarkKind::Chapel | LandmarkKind::MarketHall)
            || !((mark.x - town.x).hypot(mark.y - town.y) < town.core_m + 60.0)
        {
            continue;
        }
        let r = mark.kind.footprint_m() * 2.0 + 21.0;
        let count = (2.0 * std::f64::consts::PI * r / 10.0) as usize;
        for k in 0..count {
            let a = k as f64 / count as f64 * 2.0 * std::f64::consts::PI;
            let (x, y) = (mark.x + a.cos() * r, mark.y + a.sin() * r);
            if plan.occupied(x, y, 3.0) || map.nearest_road(x, y).is_some_and(|h| h.distance_m < h.half_width + 4.0) || !(map.terrain(x, y) > 1.5) {
                continue;
            }
            plan.lot(K::Broadleaf, LIME, x, y, map.height(x, y) - 0.2, (a * 3.0) as f32, 0.9);
        }
    }
}

/// Farmsteads out along each town's roads: the farmhouse facing the road, its barn square to it across a yard walled
/// on the road side, an orchard behind.
pub(super) fn farmsteads(w: &World, plan: &mut Plan) {
    let map = &w.map;
    for town in &map.towns {
        let Some(j) = map.junction(&town.junction) else { continue };
        let count = match town.kind {
            TownKind::Hamlet => 2,
            TownKind::Village => 3,
            TownKind::Market | TownKind::Harbour => 2,
        };
        let roads: Vec<&Road> = map.roads.iter().filter(|r| r.from == town.junction || r.to == town.junction).collect();
        if roads.is_empty() {
            continue;
        }
        for n in 0..count {
            let hash = cell_hash(j.x as i64 + n as i64 * 977, j.y as i64);
            let road = roads[(hash % roads.len() as u64) as usize];
            let out = town.core_m() + 60.0 + unit(hash, 1) * (town.spread_m() * 0.75 - town.core_m() - 60.0).max(40.0);
            let at = if road.from == town.junction { out } else { road.length_m() - out };
            if !(at > 20.0 && at < road.length_m() - 20.0) {
                continue;
            }
            let side = if unit(hash, 2) < 0.5 { 1.0 } else { -1.0 };
            farmstead(road, at, side, hash, town.style == TownStyle::Limburg, w, plan);
        }
    }
}

fn farmstead(road: &Road, at: f64, side: f64, hash: u64, limburg: bool, w: &World, plan: &mut Plan) {
    let map = &w.map;
    let f = frame(road, at);
    let hw = road.half_width_at(at);
    let (depth, length) = (HOUSE_STYLES[0].0 as f64, HOUSE_STYLES[0].1 as f64);
    let house_at = hw + 36.0;
    let (hx, hy) = f.at(house_at, side);
    let house = Footprint { x: hx, y: hy, front: f.facing(side), half_depth: depth / 2.0, half_front: length / 2.0 };
    // The barn beyond the yard, along the road from the house, its long front facing back across the yard.
    let barn_v = 2;
    let (bd, bl) = (HOUSE_STYLES[barn_v].0 as f64 * 1.2, HOUSE_STYLES[barn_v].1 as f64 * 1.2);
    let along = if unit(hash, 5) < 0.5 { 1.0 } else { -1.0 };
    let bf = frame(road, at + along * (length / 2.0 + 12.0 + bd / 2.0));
    let (bx, by) = bf.at(house_at + 4.0, side);
    let front = (-along * bf.heading.cos(), -along * bf.heading.sin());
    let barn = Footprint { x: bx, y: by, front, half_depth: bd / 2.0, half_front: bl / 2.0 };
    if !buildable(w, &house, 22.0) || !buildable(w, &barn, 22.0) || !plan.clear(&house, 3.0) || !plan.clear(&barn, 3.0) {
        return;
    }
    plan.claim(house);
    plan.claim(barn);
    // A Limburg farm builds its house in vakwerk and its barn as the long cottage's barn end.
    let (house_v, barn_model) = if limburg { (16, 17) } else { (0, barn_v) };
    plan.lot(K::House, house_v, hx, hy, map.height(hx, hy) - 0.3, f.turn(side), 1.0);
    let barn_turn = front.1.atan2(front.0) as f32;
    plan.lot(K::House, barn_model, bx, by, map.height(bx, by) - 0.3, barn_turn, 1.2);
    // The yard's wall on the road side, a gap for the gate.
    for k in 0..4 {
        if k == 1 {
            continue;
        }
        let (wx, wy) = frame(road, at + along * (k as f64 * WALL_M - length / 2.0 + WALL_M / 2.0)).at(hw + 29.0, side);
        if !plan.occupied(wx, wy, 1.0) {
            plan.lot(K::StoneWall, 0, wx, wy, map.height(wx, wy), f.heading as f32, 1.0);
        }
    }
    // The orchard behind: apple trees in rows.
    for i in 0..3 {
        for j in 0..3 {
            let of = frame(road, at - along * (4.0 + i as f64 * 8.0));
            let (ox, oy) = of.at(house_at + depth / 2.0 + 10.0 + j as f64 * 8.0, side);
            if plan.occupied(ox, oy, 3.0) || !(slope_at(ox, oy, map.terrain(ox, oy), w) < 0.25) || !(map.terrain(ox, oy) > 1.5) {
                continue;
            }
            let s = unit(cell_hash(ox as i64, oy as i64), 0);
            plan.lot(K::Broadleaf, APPLE, ox, oy, map.height(ox, oy) - 0.2, (s * std::f64::consts::TAU) as f32, (0.75 + s * 0.3) as f32);
        }
    }
}
