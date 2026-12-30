//! Imported islands moored off Aeolia and ridden: a loop round, an out-and-back there and back (ZephyrKit's former
//! `ImportedRouteTests`).
use crate::fixtures::{aeolia, build, world_with};
use std::sync::OnceLock;
use world::climb_data::ClimbData;
use world::climb_island::MOORING_FLOOR_M;
use world::land::EXTENT;
use world::landmarks::{self, LandmarkKind};
use world::route::RouteStyle;
use world::route_library;
use world::segments::SegmentKind;
use world::WorldMap;

/// A world with both test routes moored off Aeolia, built once: worlds take seconds to build.
fn imported() -> &'static (Vec<ClimbData>, WorldMap) {
    static WORLD: OnceLock<(Vec<ClimbData>, WorldMap)> = OnceLock::new();
    WORLD.get_or_init(|| {
        let climbs = vec![build("out-and-back").climb, build("loop").climb];
        let world = world_with(climbs.clone());
        (climbs, world)
    })
}

#[test]
fn imported_islands_are_moored_clear_of_everything_else() {
    let (climbs, world) = imported();
    let ours: Vec<_> = world.islands.iter().filter(|i| i.climb.is_imported).collect();
    assert_eq!(ours.iter().map(|i| &i.id).collect::<Vec<_>>(), climbs.iter().map(|c| &c.id).collect::<Vec<_>>());
    assert_eq!(world.islands.len(), aeolia().islands.len() + 2);
    for island in ours {
        // Out in the sea beyond Aeolia and the classic climbs, north still up, no bridge.
        assert!(island.max_y < EXTENT.min_y);
        for other in world.islands.iter().filter(|o| o.id != island.id) {
            let apart = island.max_x < other.min_x || other.max_x < island.min_x || island.max_y < other.min_y || other.max_y < island.min_y;
            assert!(apart, "{} overlaps {}", island.id, other.id);
        }
        let foot = island.foot_junction();
        assert!(!world.roads.iter().any(|r| r.to == foot && r.from != foot));
        let road = island.road();
        assert!(road.iter().map(|s| s.elevation_m).fold(f64::INFINITY, f64::min) >= MOORING_FLOOR_M - 0.01);
        // The ground under the road is the island's own, standing out of the sea.
        let mid = road[road.len() / 2];
        assert!((world.terrain(mid.x, mid.y) - mid.elevation_m).abs() < 25.0);
        assert_eq!(world.island(mid.x, mid.y).map(|i| &i.id), Some(&island.id));
    }
}

#[test]
fn a_loop_rides_round_and_an_out_and_back_rides_there_and_back() {
    let (climbs, world) = imported();
    let routes = route_library::imported(world);
    assert_eq!(routes.iter().map(|r| &r.id).collect::<Vec<_>>(), climbs.iter().map(|c| &c.id).collect::<Vec<_>>());
    let (out, round) = (routes.first().unwrap(), routes.last().unwrap());
    let foot = world.islands.iter().find(|i| i.id == out.id).unwrap().foot_junction();
    let out_road = world.roads.iter().find(|r| r.from == foot).unwrap();
    assert!(out.is_loop && round.is_loop);
    assert!((out.length_m() - 2.0 * out_road.length_m()).abs() < 30.0);
    assert!(out.traversals.len() == 2 && round.traversals.len() == 1);
    assert!(out.style == RouteStyle::Alpine || out.style == RouteStyle::Hills);
    // Its climb is a timed segment, met on the way up.
    let id = format!("{}-climb-1", out.id);
    assert!(out.segments.iter().any(|s| s.segment.kind == SegmentKind::Climb && s.segment.id == id && s.segment.name == "Mur de Huy"));
    assert!(!out.climbs.is_empty());
}

#[test]
fn the_imported_climb_gets_its_landmarks() {
    let (_, world) = imported();
    let marks = landmarks::place(world);
    let island = world.islands.iter().find(|i| i.climb.is_imported).unwrap();
    assert!(marks.iter().any(|m| m.kind == LandmarkKind::ClimbBanner && island.contains(m.x, m.y)));
}
