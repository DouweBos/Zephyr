//! Tunnels in the island tool (spec/composites/tunnels.md): added, set and removed through commands saving only
//! their road's line, validated for cover, grade, bends and room, and listed by show-road and profile. On the shipped
//! design with the test road (`ride-engine/tests/tunnels/ridgeway.json`) added.
mod common;
use common::{changed_lines, preview, shipped};
use island::edit::{Edit, RoadSettings};
use island::editor::Editor;
use island::json::Json;
use island::validation::check;
use std::collections::BTreeSet;

const ROAD: &str = "Ridgeway Tunnel Road";

fn with_road() -> Editor {
    let mut e = shipped();
    let settings = RoadSettings { road_class: Some("country".into()), radius: Some(400.0), max_grade: Some(0.05), ..Default::default() };
    let path = vec![vec![4.4, 4.1], vec![3.4, 5.4], vec![1.8, 6.6], vec![0.3, 7.3]];
    e.apply(&Edit::AddRoad { name: ROAD.into(), from: "ridge-foot".into(), to: "north-bay".into(), path, settings }).unwrap();
    e
}

fn add(road: &str, from: f64, to: f64) -> Edit {
    Edit::AddTunnel { road: road.into(), from, to, style: "rock".into(), name: None }
}

/// The tunnel problems validation names, by code.
fn codes(e: &Editor) -> BTreeSet<String> {
    check(e).into_iter().filter(|i| i.code.starts_with("tunnel")).map(|i| i.code).collect()
}

fn length(e: &Editor, road: &str) -> f64 {
    preview(e).road(road).unwrap().length_m()
}

#[test]
fn a_tunnel_is_added_set_and_removed_saving_only_its_line() {
    let mut e = with_road();
    let base = e.text();
    e.apply(&Edit::AddTunnel { road: ROAD.into(), from: 2300.0, to: 3900.0, style: "rock".into(), name: Some("Ridgeway Tunnel".into()) }).unwrap();
    assert!(changed_lines(&base, &e.text()) <= 2, "{} lines", changed_lines(&base, &e.text()));
    assert!(e.text().contains(r#""tunnels": [[0.3022, 0.5125, "rock", "Ridgeway Tunnel"]]"#), "{}", e.text().lines().find(|l| l.contains("tunnels")).unwrap_or(""));
    let built = preview(&e).road(ROAD).unwrap().tunnels.clone();
    assert_eq!(built.len(), 1);
    assert!((built[0].start_m - 2300.0).abs() <= 10.0 && (built[0].end_m - 3900.0).abs() <= 10.0);
    let before = e.text();
    e.apply(&Edit::SetTunnel { road: ROAD.into(), index: 0, from: None, to: None, style: Some("masonry".into()), name: Some(String::new()) }).unwrap();
    assert_eq!(changed_lines(&before, &e.text()), 1);
    assert!(e.text().contains(r#"[[0.3022, 0.5125, "masonry"]]"#));
    e.apply(&Edit::RemoveTunnel { road: ROAD.into(), index: 0 }).unwrap();
    assert_eq!(e.text(), base, "the last one out takes the key with it");
    for _ in 0..3 {
        e.undo();
    }
    assert_eq!(e.text(), base);
    // Refused: backwards, off the road, an unknown style, a tunnel that isn't there.
    assert!(e.apply(&add(ROAD, 3000.0, 2000.0)).is_err());
    assert!(e.apply(&add(ROAD, 7000.0, 99_000.0)).is_err());
    assert!(e.apply(&Edit::AddTunnel { road: ROAD.into(), from: 2300.0, to: 3900.0, style: "brick".into(), name: None }).is_err());
    assert!(e.apply(&Edit::RemoveTunnel { road: ROAD.into(), index: 0 }).is_err());
    assert_eq!(e.text(), base);
}

#[test]
fn a_tunnel_needs_cover_a_gentle_grade_and_room_at_its_portals() {
    let mut e = with_road();
    e.apply(&add(ROAD, 2300.0, 3900.0)).unwrap();
    assert!(codes(&e).is_empty(), "{:?}", check(&e).iter().filter(|i| i.code.starts_with("tunnel")).collect::<Vec<_>>());
    // Out past the hill: the roof comes out of the ground.
    let mut low = with_road();
    low.apply(&add(ROAD, 3000.0, 5600.0)).unwrap();
    assert!(codes(&low).contains("tunnel-roof-exposed"), "{:?}", codes(&low));
    assert!(check(&low).iter().any(|i| i.code == "tunnel-roof-exposed" && i.error));
    // Its portals where the hill has barely begun.
    let mut open = with_road();
    open.apply(&add(ROAD, 1700.0, 3900.0)).unwrap();
    assert!(codes(&open).contains("tunnel-portal-in-open"), "{:?}", codes(&open));
    // A little further in, the hill over it is still thin.
    let mut thin = with_road();
    thin.apply(&add(ROAD, 1900.0, 3900.0)).unwrap();
    assert!(check(&thin).iter().any(|i| i.code == "tunnel-cover-thin" && !i.error), "{:?}", codes(&thin));
    // Up the col's steep side and round its hairpins.
    let col = "Col du Vent, south side";
    let mut steep = shipped();
    let p = preview(&steep);
    let road = p.road(col).unwrap();
    let bend = road.hairpins()[0].index as f64 * world::route::SPACING;
    steep.apply(&add(col, bend - 150.0, bend + 150.0)).unwrap();
    let found = check(&steep);
    assert!(found.iter().any(|i| i.code == "tunnel-too-steep" && i.error), "{:?}", codes(&steep));
    assert!(found.iter().any(|i| i.code == "tunnel-bend-too-tight" && !i.error));
}

#[test]
fn a_tunnel_keeps_off_bridges_towns_junctions_and_other_tunnels() {
    let mut e = with_road();
    e.apply(&add(ROAD, 10.0, 400.0)).unwrap();
    assert!(codes(&e).contains("tunnel-at-junction"));
    let mut e = with_road();
    e.apply(&add(ROAD, 2300.0, 3000.0)).unwrap();
    e.apply(&add(ROAD, 2900.0, 3900.0)).unwrap();
    assert!(codes(&e).contains("tunnels-overlap"));
    let mut e = with_road();
    e.apply(&add(ROAD, 3000.0, 3020.0)).unwrap();
    assert!(codes(&e).contains("tunnel-too-short"));
    // Harbour Road's last fifth runs through a town.
    let mut e = shipped();
    let l = length(&e, "Harbour Road");
    e.apply(&add("Harbour Road", l * 0.8, l * 0.9)).unwrap();
    assert!(codes(&e).contains("tunnel-in-town"));
    // The Summit Bridge is a deck; a river crossing a bridge.
    let mut e = shipped();
    let l = length(&e, "Summit Bridge");
    e.apply(&add("Summit Bridge", l * 0.4, l * 0.6)).unwrap();
    assert!(codes(&e).contains("tunnel-on-bridge"));
    let mut e = shipped();
    let p = preview(&e);
    let (name, span) = p.roads.iter().find_map(|r| r.bridges.iter().find(|b| b.0 > 200.0 && b.1 < r.length_m() - 200.0).map(|b| (r.name.clone(), *b))).unwrap();
    e.apply(&add(&name, span.0 - 5.0, span.1 + 200.0)).unwrap();
    assert!(codes(&e).contains("tunnel-on-bridge"), "{name}: {:?}", codes(&e));
    for code in ["tunnel-at-junction", "tunnels-overlap", "tunnel-too-short", "tunnel-in-town", "tunnel-on-bridge"] {
        assert!(check(&e).iter().chain(check(&with_road()).iter()).all(|i| i.code != code || i.error));
    }
}

#[test]
fn show_road_and_profile_mark_the_tunnel() {
    let mut e = with_road();
    e.apply(&Edit::AddTunnel { road: ROAD.into(), from: 2300.0, to: 3900.0, style: "masonry".into(), name: Some("Ridgeway Tunnel".into()) }).unwrap();
    let args = Json::object(vec![("road", Json::str(ROAD))]);
    let shown = island::queries::run("show-road", &args, &e).unwrap();
    let t = &shown.get("tunnels").unwrap().as_array().unwrap()[0];
    assert_eq!(t.str_at("style"), Some("masonry"));
    assert_eq!(t.str_at("name"), Some("Ridgeway Tunnel"));
    assert!((t.get("lengthM").unwrap().as_num().unwrap() - 1600.0).abs() <= 20.0);
    assert!(t.get("steepest").unwrap().as_num().unwrap() <= 0.05);
    assert!(t.get("leastCoverM").unwrap().as_num().unwrap() > 3.0);
    let profile = island::queries::run("profile", &args, &e).unwrap();
    let stretches = profile.get("tunnels").unwrap().as_array().unwrap();
    assert_eq!(stretches[0].numbers_of().unwrap().len(), 2);
    // A road without tunnels lists none.
    let plain = Json::object(vec![("road", Json::str("Ridgeway"))]);
    assert!(island::queries::run("show-road", &plain, &e).unwrap().get("tunnels").is_none());
    assert!(island::queries::run("profile", &plain, &e).unwrap().get("tunnels").is_none());
}
