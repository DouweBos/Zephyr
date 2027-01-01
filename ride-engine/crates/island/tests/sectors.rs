//! A road's surfaces in the island tool (spec/composites/island-editor.md): sectors added, set and removed through
//! commands, only their road's lines changed, the world laying them, and bad ones refused and reported.
mod common;
use common::{changed_lines, preview, shipped};
use island::edit::{Edit, RoadSettings, SectorRow};
use island::editor::Editor;
use island::validation::check;
use std::collections::BTreeSet;
use world::surface::RoadSurface;

const SHIPPED: &str = island::shipped::TEXT;

fn sector(from: f64, to: f64, surface: &str, name: Option<&str>) -> SectorRow {
    SectorRow { from, to, surface: surface.into(), name: name.map(String::from) }
}

fn add(road: &str, s: SectorRow) -> Edit {
    Edit::AddSector { road: road.into(), sector: s }
}

fn surface_at(e: &Editor, road: &str, share: f64) -> RoadSurface {
    let p = preview(e);
    let r = p.road(road).unwrap();
    r.surface_at(r.length_m() * share)
}

#[test]
fn sectors_are_added_and_removed_changing_only_their_road() {
    let mut e = shipped();
    e.apply(&add("Polder Lane", sector(0.6, 0.7, "gravel", None))).unwrap();
    e.apply(&add("Polder Lane", sector(0.2, 0.4, "bricks", Some("Polder Bricks")))).unwrap();
    assert!(e.text().contains(r#""sectors": [[0.2, 0.4, "bricks", "Polder Bricks"], [0.6, 0.7, "gravel"]]"#), "kept in order along it");
    // Within Polder Lane's own lines: a new key lays its name and class a line each, as set-road does.
    assert!(changed_lines(SHIPPED, &e.text()) <= 9, "{} lines", changed_lines(SHIPPED, &e.text()));
    assert_eq!(surface_at(&e, "Polder Lane", 0.3), RoadSurface::Bricks);
    e.apply(&Edit::RemoveSector { road: "Polder Lane".into(), index: 0 }).unwrap();
    assert_eq!(surface_at(&e, "Polder Lane", 0.3), RoadSurface::Asphalt);
    e.apply(&Edit::RemoveSector { road: "Polder Lane".into(), index: 0 }).unwrap();
    let lane = common::list(&e, "roads").iter().find(|r| r.str_at("name") == Some("Polder Lane")).unwrap().clone();
    assert!(lane.get("sectors").is_none(), "the last one out takes the key with it");
    for _ in 0..4 {
        e.undo();
    }
    assert_eq!(e.text(), SHIPPED);
    // On a road with sectors already, only their line changes (wrapped at 120 columns).
    e.apply(&add("Ridgeway", sector(0.1, 0.2, "cobbles", None))).unwrap();
    assert_eq!(changed_lines(SHIPPED, &e.text()), 3);
    assert!(e.text().contains(r#"[0.1, 0.2, "cobbles"], [0.3, 0.52, "gravel", "Ridgeway Strade"]"#));
    assert!(e.apply(&Edit::RemoveSector { road: "Ridgeway".into(), index: 3 }).is_err());
    e.undo();
    assert_eq!(e.text(), SHIPPED);
}

#[test]
fn set_road_replaces_the_sectors_and_the_world_lays_them() {
    let mut e = shipped();
    let set = |rows: Vec<SectorRow>| Edit::SetRoad { name: "Polder Lane".into(), settings: RoadSettings { sectors: Some(rows), ..Default::default() } };
    e.apply(&set(vec![sector(0.5, 0.9, "boardwalk", None), sector(0.1, 0.3, "cobbles", Some("Lane Pavé"))])).unwrap();
    assert_eq!(surface_at(&e, "Polder Lane", 0.2), RoadSurface::Cobbles);
    assert_eq!(surface_at(&e, "Polder Lane", 0.7), RoadSurface::Boardwalk);
    assert_eq!(surface_at(&e, "Polder Lane", 0.4), RoadSurface::Asphalt);
    let p = preview(&e);
    let named = p.road("Polder Lane").unwrap().surfaces.iter().any(|s| s.name.as_deref() == Some("Lane Pavé"));
    assert!(named, "a named sector keeps its name on the road");
    e.apply(&set(vec![])).unwrap();
    let lane = common::list(&e, "roads").iter().find(|r| r.str_at("name") == Some("Polder Lane")).unwrap().clone();
    assert!(lane.get("sectors").is_none(), "[] leaves none");
    // As a command and its arguments.
    let args = island::json::Json::parse(r#"{"road": "Polder Lane", "sectors": [[0.1, 0.3, "gravel"]]}"#).unwrap();
    e.apply(&Edit::new("set-road", &args).unwrap()).unwrap();
    assert_eq!(surface_at(&e, "Polder Lane", 0.2), RoadSurface::Gravel);
    assert!(Edit::new("set-road", &island::json::Json::parse(r#"{"road": "Polder Lane", "sectors": [[0.1]]}"#).unwrap()).is_err());
}

#[test]
fn bad_sectors_are_refused_and_reported() {
    let mut e = shipped();
    let backwards = e.apply(&add("Polder Lane", sector(0.5, 0.4, "gravel", None))).unwrap_err();
    assert!(backwards.contains("isn't a stretch of it"), "{backwards}");
    assert!(e.apply(&add("Polder Lane", sector(0.5, 1.2, "gravel", None))).is_err(), "off its end");
    let lava = e.apply(&add("Polder Lane", sector(0.1, 0.2, "lava", None))).unwrap_err();
    assert!(lava.contains("a surface is asphalt, worn, cobbles, gravel, bricks, boardwalk"), "{lava}");
    let overlap = e.apply(&add("Ridgeway", sector(0.4, 0.6, "cobbles", None))).unwrap_err();
    assert!(overlap.contains("overlap"), "{overlap}");
    assert!(e.apply(&add("Nowhere", sector(0.1, 0.2, "gravel", None))).is_err());
    assert!(!e.is_edited());
    let text = SHIPPED.replacen(
        r#""sectors": [[0.3, 0.52, "gravel", "Ridgeway Strade"], [0.66, 0.86, "gravel", "Beacon Track"]]"#,
        r#""sectors": [[0.3, 0.7, "gravel", "Ridgeway Strade"], [0.66, 1.2, "lava", "Beacon Track"]]"#,
        1,
    );
    let codes: BTreeSet<String> = check(&Editor::new(&text, None).unwrap()).into_iter().filter(|i| i.subject == "Ridgeway").map(|i| i.code).collect();
    for code in ["sector-off-road", "sectors-overlap", "sector-kind-unknown"] {
        assert!(codes.contains(code), "{code} in {codes:?}");
    }
}
