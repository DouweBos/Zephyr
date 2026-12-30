//! The island's life in the tiles: the fans the life layout places, and the mills' sails as a placement of their own
//! (Swift `LifeRecordingTests`).

mod common;

use common::*;
use meshes::scenery::SceneryKind as K;
use meshes::tiles;
use world::landmarks::LandmarkKind;
use world::life::LifeKind;
use world::segments::SegmentKind;

#[test]
fn tiles_carry_the_life_world_life_places() {
    let w = world();
    let route = route("ventoux-bedoin");
    let top = route.segments.iter().find(|s| s.segment.kind == SegmentKind::Climb).expect("a climb segment");
    let here = route.position(top.end_m);
    let key = key0(here.x, here.y);
    let fans = tiles::build(key, w).scenery.instances.iter().filter(|i| i.kind == K::Fan).count();
    let placed = world::life::spots(life(), key.min_x(), key.min_y(), key.size(), &w.map, true)
        .iter()
        .filter(|s| s.kind == LifeKind::Fan)
        .count();
    assert!(fans > 0);
    assert_eq!(fans, placed);
}

#[test]
fn mills_carry_their_sails_apart() {
    let w = world();
    let marks = w.landmarks();
    // The first mill whose tile carries sails is enough; the rest aren't built.
    let mut sails = 0;
    for mark in marks.iter().filter(|m| m.kind == LandmarkKind::Windmill) {
        if sails == 0 {
            sails += tiles::build(key0(mark.x, mark.y), w).scenery.instances.iter().filter(|i| i.kind == K::Sails).count();
        }
    }
    assert!(sails > 0);
}
