//! The island's life as placements (app `LifeScenery.swift`): fans, animals, sailing boats, flags, bunting and the
//! windmills' sails, where the world's life layout puts them.

use crate::drawn_ground::{surface, DrawnGround};
use crate::place::common::place;
use crate::place::scenery::in_tile;
use crate::scenery::{SceneryKind as K, TileScenery};
use crate::simd::{M4, PI, V3};
use crate::tiles::{road_lift, TileKey};
use crate::World;
use world::landmarks::LandmarkKind;
use world::life::{LifeKind, LifeSpot};

const FLAGS: usize = 6;
/// Where the smock mill's windshaft meets its sails, in the mill's frame: the sails file's origin, turned about z.
const WINDMILL_HUB: V3 = V3::new(0.0, 20.7, -4.0);

/// Everything but the animals, placed once (`WorldLife.aeolia`).
fn fixed(w: &World) -> std::sync::Arc<Vec<LifeSpot>> {
    w.memo("life", |w| world::life::place(&w.map))
}

/// The life in a tile: people, flags, bunting and boats out to level 1, animals on the nearest tiles only.
pub fn life(key: TileKey, w: &World, ground: Option<&DrawnGround>, out: &mut TileScenery) {
    if key.level > 1 {
        return;
    }
    let spots = world::life::spots(&fixed(w), key.min_x(), key.min_y(), key.size(), &w.map, key.level == 0);
    let lanes = &crate::place::sea::sea(w).lanes;
    for spot in &spots {
        // A yacht's circle keeps off the boats' lanes.
        if spot.kind == LifeKind::Sailboat {
            let (cx, cy) = world::life::sailing_centre(spot.x, spot.y, spot.heading);
            if !crate::place::harbours::off_lanes(lanes, cx, cy, world::life::SAILING_RADIUS_M + 60.0) {
                continue;
            }
        }
        // Nobody stands on a sunken lane's steep banks.
        if spot.kind != LifeKind::Sailboat && crate::bank_skin::dips(w, spot.x, spot.y) {
            continue;
        }
        let h = if spot.kind == LifeKind::Sailboat {
            world::land::SEA_LEVEL
        } else {
            surface(spot.x, spot.y, w, ground, road_lift(key))
        };
        // Models face -z, which `place` turns to a quarter turn left of its angle.
        let facing = spot.heading as f32 - PI / 2.0;
        let variant = spot.variant as usize;
        match spot.kind {
            LifeKind::Fan => out.place(K::Fan, variant + 8 * spot.pose as usize, place(spot.x, spot.y, h, facing, 1.0)),
            LifeKind::Cow => out.place(K::Cow, variant, place(spot.x, spot.y, h, facing, 1.0)),
            LifeKind::Sheep => out.place(K::Sheep, variant, place(spot.x, spot.y, h, facing, 1.0)),
            LifeKind::Horse => out.place(K::Horse, variant, place(spot.x, spot.y, h, facing, 1.0)),
            LifeKind::Sailboat => out.place(K::Sailboat, variant, place(spot.x, spot.y, h, facing, 1.0)),
            LifeKind::Flag => out.place(K::Flag, (FLAGS - 1).min(variant), place(spot.x, spot.y, h, spot.heading as f32, 1.0)),
            LifeKind::Bunting => {
                let mut m = place(spot.x, spot.y, h, spot.heading as f32, 1.0);
                m.cols[2] *= spot.span_m as f32;
                out.place(K::Bunting, variant, m);
            }
        }
    }
    let marks = w.landmarks();
    for mark in marks.iter().filter(|m| m.kind == LandmarkKind::Windmill && in_tile(key, m.x, m.y)) {
        // As `landmarks` stands the mill, then up and out to its hub.
        let mill = place(mark.x, mark.y, w.map.height(mark.x, mark.y) - 0.3, mark.heading as f32, 1.0);
        let hub = M4::translation(WINDMILL_HUB);
        out.place(K::Sails, 0, mill * hub);
    }
}
