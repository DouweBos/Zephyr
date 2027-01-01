//! The towns' houses: terraces in the cores, scattered houses beyond (app `TownScenery.swift` and `Scenery.villages`).
// `!(a < b)` mirrors Swift's guards, which a NaN fails.
#![allow(clippy::neg_cmp_op_on_partial_ord, clippy::nonminimal_bool)]

use crate::place::common::place;
use crate::place::scenery::{on_the_shore, seeded, slope_at};
use crate::random::SeededRandom;
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::simd::PI;
use crate::tiles::TileKey;
use crate::World;
use std::sync::Arc;
use world::design::{TownKind, TownStyle};

/// Where houses stand: Aeolia's towns, and the climb islands' villages round their feet.
#[derive(Clone, Copy, Debug)]
pub struct Settlement {
    pub x: f64,
    pub y: f64,
    pub kind: TownKind,
    pub core_m: f64,
    pub spread_m: f64,
    pub style: TownStyle,
}

/// The detached houses' footprints, (width, length) (`Scenery.houseStyles`).
pub const HOUSE_STYLES: [(f32, f32); 6] = [(7.0, 10.0), (8.0, 7.0), (6.5, 12.0), (7.5, 9.0), (6.0, 9.0), (12.0, 16.0)];
const COTTAGES: [usize; 2] = [2, 4];
/// Limburg's houses (`town_style`), each with its (width, length): a vakwerk house, a long vakwerk cottage with its
/// barn end, and a marl cottage, built on the lots of the village house, the long cottage and the cottage.
pub const LIMBURG_HOUSES: [(usize, (f32, f32)); 3] = [(16, (7.0, 10.0)), (17, (6.5, 12.0)), (18, (6.0, 9.0))];

/// The Limburg house standing in for a plain one on the same lot.
pub fn limburg_house(variant: usize, pick: u64) -> usize {
    match variant {
        0 | 3 => 16,
        2 | 5 => 17,
        1 | 4 => 18,
        _ => LIMBURG_HOUSES[(pick % 3) as usize].0,
    }
}
pub const WAREHOUSE: usize = 5;
/// The terraced town houses' (frontage, café tables), all 10 m deep (`Scenery.townHouseStyles`).
pub const TOWN_HOUSE_STYLES: [(f32, bool); 10] = [
    (5.2, false), (6.0, true), (4.8, false), (6.6, false), (5.6, false),
    (7.0, false), (5.0, true), (6.2, false), (5.4, false), (6.4, false),
];
pub const TOWN_HOUSE_DEPTH: f32 = 10.0;
pub const FIRST_TOWN_HOUSE: usize = HOUSE_STYLES.len();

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
                    return Some(Settlement { x: j.x, y: j.y, kind: town.kind, core_m: town.core_m(), spread_m: town.spread_m(), style: town.style });
                }
                // The col, the beacon and the lighthouse stand alone; the islands' feet keep a village.
                feet.contains(&j.id).then_some(Settlement { x: j.x, y: j.y, kind: TownKind::Village, core_m: 0.0, spread_m: 420.0, style: TownStyle::Plain })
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

/// Round a hamlet's junction, where its own houses gather (`town_plan`).
pub fn in_hamlet(w: &World, x: f64, y: f64) -> bool {
    settlements(w).iter().any(|s| s.kind == TownKind::Hamlet && (s.x - x).hypot(s.y - y) < crate::place::town_plan::HAMLET_M + 15.0)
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

/// Houses here and there along the roads round the towns, side-on to the road, then the towns' own plan
/// (`town_plan`): their cores several rows deep, their greens and farmsteads.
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
            if in_town_core(w, x, y) || in_hamlet(w, x, y) {
                continue;
            }
            let h = w.map.terrain(x, y);
            if !(h > 1.5 && slope_at(x, y, h, w) < 0.18) || w.near_landmark(x, y) || on_the_shore(x, y, w) {
                continue;
            }
            let variant = scattered_house(town.kind, pick);
            let variant = if town.style == TownStyle::Limburg { limburg_house(variant, pick as u64) } else { variant };
            let transform = place(x, y, w.map.height(x, y) - 0.3, road.heading as f32 + PI / 2.0, 1.0);
            out.place(K::House, variant, transform);
        }
    }
    crate::place::town_plan::place(key, w, out);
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
