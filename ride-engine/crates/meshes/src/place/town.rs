//! The towns' houses: terraces in the cores, scattered houses beyond (app `TownScenery.swift` and `Scenery.villages`).
// `!(a < b)` mirrors Swift's guards, which a NaN fails.
#![allow(clippy::neg_cmp_op_on_partial_ord, clippy::nonminimal_bool)]

use crate::place::common::{place, point};
use crate::place::scenery::{in_tile, on_the_shore, seeded, slope_at, BROADLEAF};
use crate::random::SeededRandom;
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::simd::PI;
use crate::tiles::TileKey;
use crate::World;
use std::sync::Arc;
use world::design::TownKind;
use world::road::Road;
use world::route::SPACING;

/// Where houses stand: Aeolia's towns, and the climb islands' villages round their feet.
#[derive(Clone, Copy, Debug)]
pub struct Settlement {
    pub x: f64,
    pub y: f64,
    pub kind: TownKind,
    pub core_m: f64,
    pub spread_m: f64,
}

/// The detached houses' footprints, (width, length) (`Scenery.houseStyles`).
const HOUSE_STYLES: [(f32, f32); 6] = [(7.0, 10.0), (8.0, 7.0), (6.5, 12.0), (7.5, 9.0), (6.0, 9.0), (12.0, 16.0)];
const COTTAGES: [usize; 2] = [2, 4];
const WAREHOUSE: usize = 5;
/// The terraced town houses' (frontage, café tables), all 10 m deep (`Scenery.townHouseStyles`).
const TOWN_HOUSE_STYLES: [(f32, bool); 10] = [
    (5.2, false), (6.0, true), (4.8, false), (6.6, false), (5.6, false),
    (7.0, false), (5.0, true), (6.2, false), (5.4, false), (6.4, false),
];
const TOWN_HOUSE_DEPTH: f32 = 10.0;
const FIRST_TOWN_HOUSE: usize = HOUSE_STYLES.len();

pub fn settlements(w: &World) -> Arc<Vec<Settlement>> {
    w.memo("settlements", |w| {
        let map = &w.map;
        let tops: Vec<String> = map.islands.iter().map(|i| i.top_junction()).collect();
        let feet: Vec<String> = map.islands.iter().map(|i| i.foot_junction()).collect();
        map.junctions
            .iter()
            .filter(|j| !tops.contains(&j.id))
            .filter_map(|j| {
                if let Some(town) = map.towns.iter().find(|t| t.junction == j.id) {
                    return Some(Settlement { x: j.x, y: j.y, kind: town.kind, core_m: town.core_m(), spread_m: town.spread_m() });
                }
                // The col, the beacon and the lighthouse stand alone; the islands' feet keep a village.
                feet.contains(&j.id).then_some(Settlement { x: j.x, y: j.y, kind: TownKind::Village, core_m: 0.0, spread_m: 420.0 })
            })
            .collect()
    })
}

pub fn settlement(w: &World, x: f64, y: f64) -> Option<Settlement> {
    let d = |s: &Settlement| (s.x - x).hypot(s.y - y);
    let all = settlements(w);
    let mut best: Option<Settlement> = None;
    for s in all.iter().filter(|s| d(s) < s.spread_m) {
        if best.as_ref().is_none_or(|b| d(s) < d(b)) {
            best = Some(*s);
        }
    }
    best
}

pub fn in_town_core(w: &World, x: f64, y: f64) -> bool {
    settlements(w).iter().any(|s| s.core_m > 0.0 && (s.x - x).hypot(s.y - y) < s.core_m + 15.0)
}

/// A house type outside the cores: farmhouses and cottages in hamlets, town houses near the harbours.
fn scattered_house(kind: TownKind, pick: i64) -> usize {
    let mix: Vec<usize> = match kind {
        TownKind::Hamlet => [0, 2].into_iter().chain(COTTAGES).collect(),
        TownKind::Village => [0, 1, 2, 3].into_iter().chain(COTTAGES).collect(),
        TownKind::Harbour | TownKind::Market => {
            [0, 1, 3].into_iter().chain(FIRST_TOWN_HOUSE..FIRST_TOWN_HOUSE + TOWN_HOUSE_STYLES.len()).collect()
        }
    };
    mix[pick as usize % mix.len()]
}

/// Houses here and there along the roads round the towns, side-on to the road; the cores are terraced instead.
pub fn villages(key: TileKey, w: &World, rng: &mut SeededRandom, out: &mut TileScenery) {
    let cell = 34.0;
    let count = (key.size() / cell) as i64;
    for j in 0..count {
        for i in 0..count {
            let x = key.min_x() + (i as f64 + 0.5) * cell;
            let y = key.min_y() + (j as f64 + 0.5) * cell;
            let roll = rng.range(0.0, 1.0);
            let pick = rng.int(0, 997);
            if !(roll < 0.5) {
                continue;
            }
            let Some(road) = w.map.nearest_road(x, y) else { continue };
            if !(road.roadside_m() > 14.0 && road.roadside_m() < 24.0) {
                continue;
            }
            // The climb islands build their own (ClimbVillages).
            let Some(town) = settlement(w, x, y) else { continue };
            if in_town_core(w, x, y) {
                continue;
            }
            let h = w.map.terrain(x, y);
            if !(h > 1.5 && slope_at(x, y, h, w) < 0.18) || w.near_landmark(x, y) || on_the_shore(x, y, w) {
                continue;
            }
            let variant = scattered_house(town.kind, pick);
            let transform = place(x, y, w.map.height(x, y) - 0.3, road.heading as f32 + PI / 2.0, 1.0);
            out.place(K::House, variant, transform);
        }
    }
    terraces(key, w, out);
    crate::place::climb_villages::climb_villages(key, w, out);
}

/// Past the level 1 tiles: the landmarks, and the towns' houses as blocks.
pub fn far_scatter(key: TileKey, w: &World) -> TileScenery {
    let mut near = TileScenery::default();
    let mut rng = seeded(key, 0xFA5);
    villages(key, w, &mut rng, &mut near);
    let mut out = TileScenery::default();
    for house in near.instances.iter().filter(|i| i.kind == K::House) {
        out.place(K::FarHouse, house.variant as usize, house.transform);
    }
    for house in near.instances.iter().filter(|i| i.kind == K::ClimbHouse) {
        out.place(K::FarClimbHouse, house.variant as usize, house.transform);
    }
    crate::place::scenery::landmarks(key, w, &mut out);
    out
}

/// Terraces down both sides of each street in a town's core, every house facing the street.
fn terraces(key: TileKey, w: &World, out: &mut TileScenery) {
    let map = &w.map;
    let (cx, cy) = key.center();
    for town in settlements(w).iter().filter(|t| t.core_m > 0.0) {
        let reach = town.core_m + key.size();
        if !((town.x - cx).abs() < reach && (town.y - cy).abs() < reach) {
            continue;
        }
        for road in map.roads.iter().filter(|r| !map.decks.contains_key(&r.id)) {
            let within = |s: &world::road::RoadSample| (s.x - town.x).hypot(s.y - town.y) < town.core_m;
            let (Some(first), Some(last)) = (road.samples.iter().position(within), road.samples.iter().rposition(within)) else {
                continue;
            };
            for side in [1.0, -1.0] {
                let span = (first as f64 * SPACING, last as f64 * SPACING);
                terrace(road, span, side, town.kind, key, w, out, false);
            }
        }
    }
    for street in &map.land().design.streets {
        let Some(road) = map.roads.iter().find(|r| r.name == street.road) else { continue };
        for side in [1.0, -1.0] {
            if street.side == 0 || street.side as f64 == side {
                let span = (street.from * road.length_m(), street.to * road.length_m());
                terrace(road, span, side, street.kind, key, w, out, true);
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn terrace(road: &Road, span: (f64, f64), side: f64, kind: TownKind, key: TileKey, w: &World, out: &mut TileScenery, outside_cores: bool) {
    let map = &w.map;
    let (mut metres, end) = span;
    let (mut k, mut previous) = (0i64, -1i64);
    let n = TOWN_HOUSE_STYLES.len() as u64;
    while metres < end {
        k += 1;
        let hash = ((road.id as i64).wrapping_mul(7919).wrapping_add(k.wrapping_mul(104_729)) as u64)
            .wrapping_add(if side > 0.0 { 0 } else { 0x9E37 });
        // Never the same front twice running; warehouses on the harbour, the odd farmhouse in a village.
        let mut pick = (hash % n) as i64;
        if pick == previous {
            pick = (pick + 1 + (hash / 13 % 3) as i64) % n as i64;
        }
        previous = pick;
        let mut variant = FIRST_TOWN_HOUSE + pick as usize;
        let mut frontage = TOWN_HOUSE_STYLES[pick as usize].0 as f64;
        let mut depth = TOWN_HOUSE_DEPTH as f64;
        if (kind == TownKind::Harbour && hash % 9 == 0) || (kind == TownKind::Village && hash % 5 == 0) {
            variant = if kind == TownKind::Harbour { WAREHOUSE } else { 1 };
            frontage = HOUSE_STYLES[variant].1 as f64;
            depth = HOUSE_STYLES[variant].0 as f64;
        }
        let at = metres + frontage / 2.0;
        metres += frontage + 0.04;
        let p = point(road, at);
        let hw = road.half_width_at(at);
        let lane = hw < 4.0;
        // Café tables stand out on the pavement of the main streets only.
        if lane && variant >= FIRST_TOWN_HOUSE && TOWN_HOUSE_STYLES[variant - FIRST_TOWN_HOUSE].1 {
            variant = FIRST_TOWN_HOUSE;
        }
        let offset = hw + if lane { 1.4 } else { 2.9 } + depth / 2.0;
        let right = (crate::num::sind(p.heading), -crate::num::cosd(p.heading));
        let x = p.x + right.0 * offset * side;
        let y = p.y + right.1 * offset * side;
        if !in_tile(key, x, y)
            || !(p.elevation > 1.5)
            || (outside_cores && in_town_core(w, p.x, p.y))
            || w.near_landmark(x, y)
            || map.junctions.iter().any(|j| (j.x - p.x).hypot(j.y - p.y) < 26.0)
        {
            continue;
        }
        // Clear of every other street, front and back, and on dry land.
        let back = (x + right.0 * depth / 2.0 * side, y + right.1 * depth / 2.0 * side);
        let Some(hit) = map.nearest_road(x, y) else { continue };
        if hit.road != road.id
            || !(map.nearest_road(back.0, back.1).map_or(99.0, |r| r.distance_m) > offset)
            || !(map.height(back.0, back.1) > world::land::SEA_LEVEL + 0.5)
        {
            continue;
        }
        // Fronts (local +x) face the street on both sides.
        let turn = p.heading as f32 + PI / 2.0 + if side > 0.0 { 0.0 } else { PI };
        out.place(K::House, variant, place(x, y, map.height(x, y) - 0.3, turn, 1.0));
        if !lane && k % 3 == 0 {
            street_tree(road, metres - 0.02, side, hw + 1.6, key, w, out);
        }
    }
}

/// A small lime at the kerb between two houses, in the main streets.
fn street_tree(road: &Road, metres: f64, side: f64, offset: f64, key: TileKey, w: &World, out: &mut TileScenery) {
    let p = point(road, metres);
    let right = (crate::num::sind(p.heading), -crate::num::cosd(p.heading));
    let x = p.x + right.0 * offset * side;
    let y = p.y + right.1 * offset * side;
    if !in_tile(key, x, y) {
        return;
    }
    let variant = metres as i64 as usize % BROADLEAF;
    out.place(K::Broadleaf, variant, place(x, y, w.map.height(x, y) - 0.1, metres as f32, 0.5));
}
