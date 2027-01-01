//! What the island editor checks and works out live (spec/composites/island-editor.md): the shipped island is clean,
//! and each kind of breakage is named.
mod common;
use common::{preview, shipped};
use island::edit::{BridgeSettings, Edit, RoadSettings, Spot};
use island::editor::Editor;
use island::validation::{check, errors};
use std::collections::BTreeSet;
use std::path::PathBuf;
use std::sync::Arc;
use world::climb_data::ClimbData;
use world::{AeoliaDesign, AeoliaLand, WorldMap, route_library};

fn s(v: &str) -> String {
    v.to_string()
}

fn codes(e: &Editor) -> BTreeSet<String> {
    check(e).into_iter().map(|i| i.code).collect()
}

fn world_map() -> WorldMap {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs");
    let mut files: Vec<_> = std::fs::read_dir(dir).unwrap().map(|e| e.unwrap().path()).collect();
    files.sort();
    let climbs = files.iter().map(|p| ClimbData::read(&std::fs::read(p).unwrap()).unwrap()).collect();
    let land = Arc::new(AeoliaLand::new(AeoliaDesign::parse(island::shipped::TEXT).unwrap()));
    WorldMap::new(land, climbs, vec![])
}

#[test]
fn the_shipped_island_has_no_problems() {
    let issues = check(&shipped());
    assert!(errors(&issues).is_empty(), "{issues:?}");
}

#[test]
fn the_preview_builds_the_same_roads_as_the_world() {
    let p = preview(&shipped());
    let world = world_map();
    // The world adds each island's climb road, and for each climb behind Summit Isle a gate lane, a run-out and the
    // spurs past its three gates.
    let hub = p.design.hub.as_ref().map_or(0, |h| h.climbs.len());
    assert_eq!(p.roads.len(), world.roads.len() - world.islands.len() - hub * 5);
    for road in &p.roads {
        assert!(road.samples == world.roads[road.id].samples, "{}", road.name);
    }
}

#[test]
fn route_lengths_and_climbing_match_the_route_library() {
    let p = preview(&shipped());
    assert_eq!(p.routes.len(), route_library::PLANS.len());
    assert!(p.routes.iter().all(|r| r.resolves()));
    for route in route_library::aeolia(&world_map()) {
        // The preview draws no gates, so a route through them is measured on Aeolia's side only.
        if !route.portals_m.is_empty() {
            continue;
        }
        let info = p.routes.iter().find(|r| r.id == route.id).unwrap();
        // Routes are resampled evenly, so their length differs from the roads' by a sample or so a road.
        assert!((info.length_m - route.length_m()).abs() < 150.0, "{}: {} vs {}", route.id, info.length_m, route.length_m());
    }
    let col = p.segments.iter().find(|s| s.id == "col-du-vent-north").unwrap();
    assert!(col.gain_m > 800.0 && col.average_grade() > 0.08);
}

#[test]
fn a_profile_follows_the_road_from_its_start() {
    let p = preview(&shipped());
    let profile = p.profile_road("Col du Vent, south side", 100.0).unwrap();
    assert_eq!(profile.first().unwrap().distance_m, 0.0);
    assert!(profile.last().unwrap().elevation_m > 900.0);
    assert!(profile.windows(2).all(|w| w[1].distance_m - w[0].distance_m <= 100.0));
    assert!(p.profile_route("tour-of-aeolia", 100.0).unwrap().last().unwrap().distance_m > 90_000.0);
}

#[test]
fn a_profile_follows_a_route_through_summit_isles_gates() {
    let design = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json");
    let mut tool = island::tool::Tool::new(&design, false, false).unwrap();
    let out = tool.run("profile", &island::json::Json::parse(r#"{"route":"market-to-the-alpe","step":100}"#).unwrap(), false);
    let reply: serde_json::Value = serde_json::from_str(&out.json.compact()).unwrap();
    let rows: Vec<[f64; 3]> = serde_json::from_value(reply["points"].clone()).unwrap_or_else(|_| panic!("{reply}"));
    // Up the Alpe past 1,800 m and back to the sea; the only jumps are the two gates, into the climb and out of it.
    assert!(rows.iter().any(|r| r[1] > 1_800.0) && rows.last().unwrap()[1] < 100.0, "{rows:?}");
    let jumps: Vec<f64> = rows.windows(2).filter(|w| (w[1][1] - w[0][1]).abs() > 20.0).map(|w| w[0][0]).collect();
    assert_eq!(jumps.len(), 2, "{jumps:?}");
}

#[test]
fn removing_a_road_breaks_the_routes_that_ride_it() {
    let mut e = shipped();
    e.apply(&Edit::RemoveRoad { name: s("Fort Street") }).unwrap();
    let issues = check(&e);
    assert!(issues.iter().any(|i| i.code == "route-broken" && i.subject == "harbour-crit"));
    assert!(issues.iter().any(|i| i.code == "segment-road-missing" && i.subject == "fort-street"));
}

#[test]
fn a_road_to_nowhere_splits_the_network() {
    let mut e = shipped();
    e.apply(&Edit::AddJunction { id: s("far-a"), name: s("Far A"), x: -2.0, y: -5.0, elevation: None }).unwrap();
    e.apply(&Edit::AddJunction { id: s("far-b"), name: s("Far B"), x: -1.6, y: -5.3, elevation: None }).unwrap();
    let lane = Edit::AddRoad { name: s("Island Lane"), from: s("far-a"), to: s("far-b"), path: vec![], settings: RoadSettings::default() };
    e.apply(&lane).unwrap();
    assert!(codes(&e).contains("network-split"));
}

#[test]
fn a_road_out_to_sea_is_caught() {
    let mut e = shipped();
    e.apply(&Edit::InsertRoadPoint { road: s("Mill Dyke"), index: 0, x: -23.5, y: 4.0, radius: None }).unwrap();
    assert!(codes(&e).contains("road-at-sea"));
}

#[test]
fn roads_meeting_away_from_a_junction_are_caught() {
    let mut e = shipped();
    // A lane from Hawthorn Green straight across the Ridgeway's line to the north-east.
    e.apply(&Edit::AddJunction { id: s("far-field"), name: s("Far Field"), x: -2.2, y: 2.0, elevation: None }).unwrap();
    let lane = Edit::AddRoad {
        name: s("Cross Lane"),
        from: s("far-field"),
        to: s("windmill-corner"),
        path: vec![vec![-3.5, 2.0]],
        settings: RoadSettings::default(),
    };
    e.apply(&lane).unwrap();
    assert!(codes(&e).contains("roads-cross"));
}

#[test]
fn a_steep_road_is_caught() {
    let mut e = shipped();
    // Pinned high in the middle, Fort Street can't keep under its limit.
    e.apply(&Edit::SetRoadPoint { road: s("Fort Street"), index: 1, radius: None, pin: Some(140.0) }).unwrap();
    assert!(codes(&e).contains("road-too-steep"));
}

#[test]
fn a_flattened_climb_is_caught() {
    let mut e = shipped();
    e.apply(&Edit::SetJunctionElevation { id: s("chapel-hill"), elevation: Some(25.0) }).unwrap();
    assert!(codes(&e).contains("climb-flattened"));
}

#[test]
fn a_landmark_on_the_road_is_caught() {
    let mut e = shipped();
    e.apply(&Edit::AddLandmark { kind: s("chapel"), name: s("Road chapel"), spot: Spot::Point(-3.4, 0.2), heading: None }).unwrap();
    assert!(codes(&e).contains("landmark-on-road"));
}

#[test]
fn a_bridge_from_nowhere_or_onto_land_is_caught() {
    let mut e = common::bridged();
    let settings = BridgeSettings { foot: Some(vec![-16.2, -8.8]), ..Default::default() };
    e.apply(&Edit::SetBridge { island: s("koppenberg"), settings }).unwrap();
    let found = codes(&e);
    assert!(found.contains("island-on-land") && found.contains("bridge-length"), "{found:?}");
}

#[test]
fn an_edit_reports_what_it_changed() {
    let before = shipped();
    let mut after = before.clone();
    after.apply(&Edit::MoveRoadPoint { road: s("Ridgeway"), index: 0, x: -3.25, y: 1.35 }).unwrap();
    let changes = island::queries::changes(&before, &after);
    let routes: Vec<&str> =
        changes.get("routes").and_then(|r| r.as_array()).unwrap().iter().filter_map(|r| r.str_at("id")).collect();
    assert!(routes.contains(&"ridgeway") && !routes.contains(&"polder-ring"));
    assert!(changes.get("errors").and_then(|r| r.as_array()).unwrap().is_empty());
}
