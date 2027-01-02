//! The island editor's edits (spec/composites/island-editor.md): each changes just its part of `aeolia.json`, the
//! world reads the result, and undo puts it back.
mod common;
use common::{bridged, changed_lines, list, preview, shipped};
use island::commands::{self, Kind};
use island::edit::{BridgeSettings, CoastRow, Edit, Pick, RegionSettings, RoadSettings, SectorRow, Spot};
use island::json::Json;
use island::river_edit::{BankArgs, RiverEdit, RiverSettings};
use std::collections::BTreeSet;
use world::design::Biome;
use world::road::RoadClass;

const SHIPPED: &str = island::shipped::TEXT;

fn s(v: &str) -> String {
    v.to_string()
}

#[test]
fn an_unedited_design_saves_exactly_as_it_was_written() {
    let e = shipped();
    assert_eq!(e.text(), SHIPPED);
    assert!(!e.is_edited());
}

#[test]
fn moving_a_road_point_changes_only_that_line_and_the_road_follows() {
    let mut e = shipped();
    e.apply(&Edit::MoveRoadPoint { road: s("Ridgeway"), index: 0, x: -3.25, y: 1.35 }).unwrap();
    assert_eq!(changed_lines(SHIPPED, &e.text()), 1);
    assert!(e.text().contains("\"path\": [[-3.25, 1.35], [-2.7, 2.6]"));
    let p = preview(&e);
    let road = p.road("Ridgeway").unwrap();
    assert!(road.samples.iter().any(|q| (q.x + 3250.0).hypot(q.y - 1350.0) < 120.0));
}

#[test]
fn undo_and_redo_step_through_the_edits() {
    let mut e = shipped();
    let original = e.text();
    let moved = Edit::MoveJunction { id: s("hawthorn"), x: -3.3, y: 0.25 };
    let renamed = Edit::RenameJunction { id: s("hawthorn"), name: s("Hawthorn End") };
    e.apply(&moved).unwrap();
    e.apply(&renamed).unwrap();
    let edited = e.text();
    assert_eq!(e.undo(), Some(renamed));
    assert_eq!(e.undo(), Some(moved));
    assert_eq!(e.text(), original);
    assert_eq!(e.undo(), None);
    e.redo();
    e.redo();
    assert_eq!(e.text(), edited);
    e.apply(&Edit::SetJunctionElevation { id: s("hawthorn"), elevation: Some(52.0) }).unwrap();
    assert!(!e.can_redo());
}

#[test]
fn a_failed_edit_leaves_the_design_as_it_was() {
    let mut e = shipped();
    assert!(e.apply(&Edit::MoveRoadPoint { road: s("Ridgeway"), index: 9, x: 0.0, y: 0.0 }).is_err());
    assert!(e.apply(&Edit::MoveJunction { id: s("nowhere"), x: 0.0, y: 0.0 }).is_err());
    assert!(e.apply(&Edit::MoveJunction { id: s("hawthorn"), x: 40.0, y: 0.0 }).is_err());
    let twice = [Edit::RemoveRoad { name: s("Ridgeway") }, Edit::RemoveRoad { name: s("Ridgeway") }];
    assert!(e.apply_all(&twice).is_err());
    assert!(!e.is_edited() && !e.can_undo());
}

#[test]
fn junctions_are_added_moved_pinned_and_removed() {
    let mut e = shipped();
    let add = |id: &str, name: &str| Edit::AddJunction { id: s(id), name: s(name), x: -6.0, y: 7.0, elevation: None };
    e.apply(&add("dune-end", "Dune End")).unwrap();
    assert!(e.apply(&add("dune-end", "Again")).is_err());
    assert!(e.apply(&add("Dune End", "Bad id")).is_err());
    e.apply(&Edit::SetJunctionElevation { id: s("dune-end"), elevation: Some(12.0) }).unwrap();
    assert_eq!(list(&e, "junctions").last().unwrap().get("elevation").and_then(|v| v.as_num()), Some(12.0));
    e.apply(&Edit::SetJunctionElevation { id: s("dune-end"), elevation: None }).unwrap();
    assert!(list(&e, "junctions").last().unwrap().get("elevation").is_none());
    e.apply(&Edit::RemoveJunction { id: s("dune-end") }).unwrap();
    assert!(e.apply(&Edit::RemoveJunction { id: s("hawthorn") }).is_err());
}

#[test]
fn roads_are_added_reshaped_and_removed() {
    let mut e = shipped();
    let lane = RoadSettings { road_class: Some(s("lane")), radius: Some(80.0), ..Default::default() };
    e.apply(&Edit::AddJunction { id: s("hawthorn-farm"), name: s("Hawthorn Farm"), x: -2.55, y: 0.75, elevation: None }).unwrap();
    let add = Edit::AddRoad { name: s("Farm Lane"), from: s("hawthorn"), to: s("hawthorn-farm"), path: vec![vec![-3.0, 0.55]], settings: lane };
    e.apply(&add).unwrap();
    assert!(e.text().contains("\"name\": \"Farm Lane\",\n      \"class\": \"lane\""));
    e.apply(&Edit::InsertRoadPoint { road: s("Farm Lane"), index: 1, x: -2.8, y: 0.6, radius: Some(60.0) }).unwrap();
    e.apply(&Edit::SetRoadPoint { road: s("Farm Lane"), index: 1, radius: Some(70.0), pin: Some(48.0) }).unwrap();
    let path: Vec<Vec<f64>> = list(&e, "roads").last().unwrap().get("path").unwrap().as_array().unwrap().iter()
        .map(|p| p.numbers_of().unwrap())
        .collect();
    assert_eq!(path, vec![vec![-3.0, 0.55], vec![-2.8, 0.6, 70.0, 48.0]]);
    e.apply(&Edit::RemoveRoadPoint { road: s("Farm Lane"), index: 0 }).unwrap();
    let p = preview(&e);
    let farm = p.road("Farm Lane").unwrap();
    assert!(farm.road_class == RoadClass::Lane && farm.length_m() > 500.0);
    assert!(e.apply(&Edit::InsertRoadPoint { road: s("River Road"), index: 0, x: 0.0, y: 0.0, radius: None }).is_err());
    e.apply(&Edit::RemoveRoad { name: s("Farm Lane") }).unwrap();
    e.apply(&Edit::RemoveJunction { id: s("hawthorn-farm") }).unwrap();
    assert_eq!(e.text(), SHIPPED);
}

#[test]
fn renaming_a_road_takes_its_landmarks_and_streets() {
    let mut e = shipped();
    let rename = RoadSettings { name: Some(s("Promenade Parade")), ..Default::default() };
    e.apply(&Edit::SetRoad { name: s("The Promenade"), settings: rename }).unwrap();
    assert_eq!(list(&e, "streets").first().unwrap().str_at("road"), Some("Promenade Parade"));
    let steep = RoadSettings { max_grade: Some(0.23), ..Default::default() };
    assert!(e.apply(&Edit::SetRoad { name: s("Chapel Wall"), settings: steep }).is_err());
    let motorway = RoadSettings { road_class: Some(s("motorway")), ..Default::default() };
    assert!(e.apply(&Edit::SetRoad { name: s("Chapel Wall"), settings: motorway }).is_err());
}

#[test]
fn land_cover_is_painted_and_reshaped() {
    let mut e = shipped();
    let heath = RegionSettings { biome: Some(s("heath")), ..Default::default() };
    e.apply(&Edit::PaintRegion { polygon: vec![vec![-2.0, -1.0], vec![-1.0, -1.0], vec![-1.5, 0.0]], settings: heath }).unwrap();
    let painted = list(&e, "regions").last().unwrap().clone();
    assert_eq!((painted.str_at("biome"), painted.str_at("name")), (Some("heath"), Some("Painted heath")));
    // Unset ground comes from the region under it: Heuvelland.
    let num = |k: &str| painted.get(k).and_then(|v| v.as_num());
    assert_eq!((num("base"), num("relief"), num("weight")), (Some(48.0), Some(22.0), Some(4.0)));
    let index = list(&e, "regions").len() as i64 - 1;
    e.apply(&Edit::InsertRegionPoint { pick: Pick::Index(index), index: 3, x: -2.2, y: -0.4 }).unwrap();
    e.apply(&Edit::MoveRegionPoint { pick: Pick::Name(s("Painted heath")), index: 0, x: -2.1, y: -1.1 }).unwrap();
    e.apply(&Edit::RemoveRegionPoint { pick: Pick::Index(index), index: 3 }).unwrap();
    assert!(e.apply(&Edit::RemoveRegionPoint { pick: Pick::Index(index), index: 0 }).is_err());
    let forest = RegionSettings { forest: Some(0.4), ..Default::default() };
    e.apply(&Edit::SetRegion { pick: Pick::Name(s("Heuvelland")), settings: forest }).unwrap();
    let downs = list(&e, "regions").iter().find(|r| r.str_at("name") == Some("Heuvelland")).unwrap();
    assert_eq!(downs.get("forest").and_then(|v| v.as_num()), Some(0.4));
    e.apply(&Edit::RemoveRegion { pick: Pick::Name(s("Painted heath")) }).unwrap();
    let tundra = RegionSettings { biome: Some(s("tundra")), ..Default::default() };
    assert!(e.apply(&Edit::SetRegion { pick: Pick::Index(0), settings: tundra }).is_err());
}

#[test]
fn a_painted_region_changes_the_ground() {
    let mut e = shipped();
    let heath = RegionSettings { biome: Some(s("heath")), ..Default::default() };
    let square = vec![vec![-3.0, -2.0], vec![-1.0, -2.0], vec![-1.0, 0.0], vec![-3.0, 0.0]];
    e.apply(&Edit::PaintRegion { polygon: square, settings: heath }).unwrap();
    assert_eq!(preview(&e).cover(-2000.0, -1000.0).0, Biome::Heath);
    assert_eq!(island::preview::make(&e.baseline).unwrap().cover(-2000.0, -1000.0).0, Biome::Fields);
}

#[test]
fn towns_and_centres_are_placed_at_junctions() {
    let mut e = shipped();
    let row = |e: &island::editor::Editor| {
        list(e, "towns").iter().find(|t| t.as_array().and_then(|a| a.first()).and_then(|v| v.as_str()) == Some("east-cross")).cloned()
    };
    e.apply(&Edit::SetTown { junction: s("east-cross"), kind: s("village"), style: None }).unwrap();
    assert_eq!(row(&e).unwrap().as_array().unwrap().last().unwrap().as_str(), Some("village"));
    e.apply(&Edit::SetCentre { junction: s("east-cross"), paving: s("cobbles"), metres: 120.0 }).unwrap();
    assert_eq!(list(&e, "centres").last().unwrap().as_array().unwrap()[0].as_str(), Some("east-cross"));
    e.apply(&Edit::SetCentre { junction: s("east-cross"), paving: s("cobbles"), metres: 0.0 }).unwrap();
    e.apply(&Edit::RemoveTown { junction: s("east-cross") }).unwrap();
    assert!(row(&e).is_none());
    assert!(e.apply(&Edit::SetTown { junction: s("east-cross"), kind: s("city"), style: None }).is_err());
}

#[test]
fn landmarks_are_placed_moved_and_removed() {
    let mut e = shipped();
    e.apply(&Edit::AddLandmark { kind: s("windmill"), name: s("Hawthorn mill"), spot: Spot::Point(-2.75, 0.95), heading: Some(0.0) }).unwrap();
    let index = list(&e, "landmarks").len() - 1;
    let by_road = Spot::Road(s("Ridgeway"), 0.1, 30.0);
    e.apply(&Edit::MoveLandmark { pick: Pick::Name(s("Hawthorn mill")), spot: by_road, heading: None }).unwrap();
    let moved = list(&e, "landmarks")[index].clone();
    assert_eq!(moved.str_at("road"), Some("Ridgeway"));
    assert!(moved.get("point").is_none());
    assert_eq!(moved.get("heading").and_then(|v| v.as_num()), Some(0.0));
    let p = preview(&e);
    let mark = p.landmarks().into_iter().find(|m| m.name == "Hawthorn mill").unwrap();
    assert!((mark.x + 3000.0).hypot(mark.y - 1500.0) < 900.0);
    let moored = Edit::MoveLandmark { pick: Pick::Name(s("Havenmouth boat")), spot: Spot::Moored(0.3, -8.9), heading: None };
    assert!(e.apply(&moored).is_err());
    assert!(e.apply(&Edit::AddLandmark { kind: s("castle"), name: s("No"), spot: Spot::Point(0.0, 0.0), heading: None }).is_err());
    e.apply(&Edit::RemoveLandmark { pick: Pick::Index(index as i64) }).unwrap();
    assert_eq!(e.text(), SHIPPED);
}

#[test]
fn a_bridge_is_re_anchored() {
    let mut e = bridged();
    let settings = BridgeSettings { bridgehead: Some(s("lighthouse")), foot: Some(vec![12.5, -9.0]), foot_elevation: Some(None), ..Default::default() };
    e.apply(&Edit::SetBridge { island: s("alpe-dhuez"), settings: settings.clone() }).unwrap();
    let bridge = list(&e, "bridges").iter().find(|b| b.str_at("island") == Some("alpe-dhuez")).unwrap().clone();
    assert_eq!(bridge.str_at("bridgehead"), Some("lighthouse"));
    assert_eq!(bridge.get("foot").unwrap().numbers_of(), Some(vec![12.5, -9.0]));
    assert!(bridge.get("footElevation").is_none());
    let p = preview(&e);
    let k = p.design.bridges.iter().position(|b| b.island == "alpe-dhuez").unwrap();
    assert_eq!(p.bridges()[k].0, (6000.0, -6600.0));
    assert!(e.apply(&Edit::SetBridge { island: s("mont-blanc"), settings }).is_err());
}

#[test]
fn the_coast_is_moved_reshaped_and_retyped() {
    let mut e = shipped();
    let points: Vec<Vec<Json>> = list(&e, "coast").iter().filter_map(|p| p.as_array().cloned()).collect();
    let count = points.len();
    let num = |p: &Vec<Json>, i: usize| p[i].as_num().unwrap();
    // The outer dyke's point nearest y = 0: pushing it out to sea grows the land there.
    let k = (0..count)
        .filter(|&i| num(&points[i], 0) < -20.0)
        .min_by(|&a, &b| num(&points[a], 1).abs().total_cmp(&num(&points[b], 1).abs()))
        .unwrap();
    let (x, y) = (num(&points[k], 0), num(&points[k], 1));
    assert!(preview(&e).ground((x - 0.6) * 1000.0, y * 1000.0) < 0.0);
    e.apply(&Edit::MoveCoastPoint { index: k as i64, x: x - 1.2, y }).unwrap();
    assert!(preview(&e).ground((x - 0.6) * 1000.0, y * 1000.0) > 0.0);
    let at = k as i64 + 1;
    e.apply(&Edit::InsertCoastPoint { index: at, x: x - 1.2, y: y + 1.5, kind: s("cliff"), height: Some(30.0) }).unwrap();
    assert_eq!(list(&e, "coast").len(), count + 1);
    assert_eq!(list(&e, "coast")[k + 1].as_array().unwrap().len(), 4);
    e.apply(&Edit::SetCoastPoint { index: at, kind: Some(s("beach")), height: None }).unwrap();
    let row = list(&e, "coast")[k + 1].as_array().unwrap().clone();
    assert!(row.len() == 3 && row[2].as_str() == Some("beach"));
    e.apply(&Edit::RemoveCoastPoint { index: at }).unwrap();
    e.apply(&Edit::MoveCoastPoint { index: k as i64, x, y }).unwrap();
    assert_eq!(e.document.get("coast"), shipped().document.get("coast"));
    assert!(e.apply(&Edit::InsertCoastPoint { index: 1, x, y, kind: s("cliff"), height: None }).is_err());
    assert!(e.apply(&Edit::SetCoastPoint { index: 0, kind: Some(s("reef")), height: None }).is_err());
    assert!(e.apply(&Edit::MoveCoastPoint { index: count as i64, x, y }).is_err());
    let coast = island::queries::run("coast", &Json::object(vec![]), &e).unwrap();
    let rows = coast.as_array().unwrap();
    assert_eq!(rows.len(), count);
    assert_eq!(rows[k].str_at("kind"), points[k][2].as_str());
}

#[test]
fn a_ridge_raises_the_ground() {
    let mut e = shipped();
    let before = preview(&e).ground(-2500.0, -1500.0);
    e.apply(&Edit::AddRidge { name: s("Test Knoll"), line: vec![vec![-2.5, -1.5, 160.0]], slope: 150.0 }).unwrap();
    assert!(preview(&e).ground(-2500.0, -1500.0) > before + 50.0);
    assert!(e.apply(&Edit::AddRidge { name: s("Flat"), line: vec![vec![-2.0, -1.0]], slope: 100.0 }).is_err());
    assert!(e.apply(&Edit::AddRidge { name: s("Flat"), line: vec![vec![-2.0, -1.0, 50.0]], slope: 0.0 }).is_err());
    e.apply(&Edit::RemoveRidge { pick: Pick::Name(s("Test Knoll")) }).unwrap();
    assert_eq!(e.text(), SHIPPED);
}

#[test]
fn flats_and_lakes_shape_the_ground() {
    let mut e = shipped();
    let (x, y) = (-3.0, -1.0);
    let before = preview(&e).ground(x * 1000.0, y * 1000.0).round();
    e.apply(&Edit::AddFlat { name: s("Test Flat"), x, y, inner: 0.3, outer: 0.8, level: before + 25.0 }).unwrap();
    assert!((preview(&e).ground(x * 1000.0, y * 1000.0) - (before + 25.0)).abs() < 3.0);
    e.apply(&Edit::RemoveFlat { pick: Pick::Name(s("Test Flat")) }).unwrap();
    let square = vec![vec![x - 0.3, y - 0.3], vec![x + 0.3, y - 0.3], vec![x + 0.3, y + 0.3], vec![x - 0.3, y + 0.3]];
    e.apply(&Edit::AddLake { name: s("Test Mere"), level: before - 4.0, polygon: square }).unwrap();
    let p = preview(&e);
    assert_eq!(p.water_level(x * 1000.0, y * 1000.0), Some(before - 4.0));
    assert!(p.ground(x * 1000.0, y * 1000.0) < before - 4.0);
    assert!(e.apply(&Edit::AddFlat { name: s("Bad"), x, y, inner: 0.8, outer: 0.3, level: 3.0 }).is_err());
    assert!(e.apply(&Edit::AddLake { name: s("Bad"), level: 3.0, polygon: vec![vec![0.0, 0.0], vec![1.0, 1.0]] }).is_err());
    e.apply(&Edit::RemoveLake { pick: Pick::Name(s("Test Mere")) }).unwrap();
    assert_eq!(e.text(), SHIPPED);
}

#[test]
fn the_shipped_climbs_wait_behind_summit_isles_gates_not_bridges() {
    assert!(world::climb_island::placements(island::shipped::design()).is_empty());
    let hub = island::shipped::design().hub.as_ref().unwrap();
    assert_eq!(hub.plaza, "gate-plaza");
    assert_eq!(hub.climbs, ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"]);
    assert_eq!(island::shipped::placements(), &hub.climbs);
}

#[test]
fn a_bridge_is_removed_and_the_hub_set() {
    let mut e = bridged();
    e.apply(&Edit::RemoveBridge { island: s("koppenberg") }).unwrap();
    assert!(list(&e, "bridges").iter().all(|b| b.str_at("island") != Some("koppenberg")));
    assert!(e.apply(&Edit::RemoveBridge { island: s("koppenberg") }).is_err());
    let mut e = shipped();
    e.apply(&Edit::SetHub { plaza: s("gate-plaza"), climbs: vec![s("alpe-dhuez"), s("koppenberg")] }).unwrap();
    assert_eq!(changed_lines(SHIPPED, &e.text()), 1);
    assert_eq!(preview(&e).design.hub.as_ref().unwrap().climbs, ["alpe-dhuez", "koppenberg"]);
    assert!(e.apply(&Edit::SetHub { plaza: s("nowhere"), climbs: vec![s("alpe-dhuez")] }).is_err());
}

#[test]
fn every_edit_reads_back_from_its_command_and_arguments() {
    let sectors = Some(vec![SectorRow { from: 0.2, to: 0.5, surface: s("cobbles"), name: None }]);
    let road = RoadSettings { road_class: Some(s("lane")), patched: Some(true), sectors, ..Default::default() };
    let region = RegionSettings { biome: Some(s("dunes")), forest: Some(0.0), climate: Some(s("alpine")), ..Default::default() };
    let bridge = BridgeSettings { foot: Some(vec![1.0, 2.0]), foot_elevation: Some(None), ..Default::default() };
    let row = |x, y, kind: &str, height| CoastRow { x, y, kind: s(kind), height };
    let a = || s("a");
    let edits = vec![
        Edit::AddJunction { id: a(), name: s("A"), x: 1.0, y: 2.0, elevation: Some(3.0) },
        Edit::MoveJunction { id: a(), x: 1.0, y: 2.0 },
        Edit::RenameJunction { id: a(), name: s("B") },
        Edit::SetJunctionElevation { id: a(), elevation: None },
        Edit::RemoveJunction { id: a() },
        Edit::AddRoad { name: s("R"), from: a(), to: s("b"), path: vec![vec![1.0, 2.0], vec![3.0, 4.0, 50.0]], settings: road.clone() },
        Edit::RemoveRoad { name: s("R") },
        Edit::SetRoad { name: s("R"), settings: road },
        Edit::MoveRoadPoint { road: s("R"), index: 1, x: 2.0, y: 3.0 },
        Edit::InsertRoadPoint { road: s("R"), index: 0, x: 1.0, y: 1.0, radius: Some(40.0) },
        Edit::RemoveRoadPoint { road: s("R"), index: 2 },
        Edit::SetRoadPoint { road: s("R"), index: 0, radius: Some(30.0), pin: Some(100.0) },
        Edit::PaintRegion { polygon: vec![vec![0.0, 0.0], vec![1.0, 0.0], vec![0.0, 1.0]], settings: region.clone() },
        Edit::SetRegion { pick: Pick::Name(s("X")), settings: region },
        Edit::RemoveRegion { pick: Pick::Index(2) },
        Edit::MoveRegionPoint { pick: Pick::Index(1), index: 0, x: 1.0, y: 1.0 },
        Edit::InsertRegionPoint { pick: Pick::Name(s("X")), index: 1, x: 2.0, y: 2.0 },
        Edit::RemoveRegionPoint { pick: Pick::Index(0), index: 1 },
        Edit::SetTown { junction: a(), kind: s("village"), style: None },
        Edit::RemoveTown { junction: a() },
        Edit::SetCentre { junction: a(), paving: s("bricks"), metres: 100.0 },
        Edit::AddLandmark { kind: s("chapel"), name: s("C"), spot: Spot::Road(s("R"), 0.5, -12.0), heading: None },
        Edit::MoveLandmark { pick: Pick::Index(3), spot: Spot::Point(1.0, 2.0), heading: Some(1.5) },
        Edit::RemoveLandmark { pick: Pick::Name(s("C")) },
        Edit::SetBridge { island: s("koppenberg"), settings: bridge },
        Edit::RemoveBridge { island: s("koppenberg") },
        Edit::SetHub { plaza: a(), climbs: vec![s("alpe-dhuez")] },
        Edit::MoveCoastPoint { index: 3, x: -12.0, y: 1.0 },
        Edit::InsertCoastPoint { index: 4, x: -12.0, y: 2.0, kind: s("cliff"), height: Some(40.0) },
        Edit::RemoveCoastPoint { index: 4 },
        Edit::SetCoastPoint { index: 2, kind: Some(s("dune")), height: None },
        Edit::AddRidge { name: s("K"), line: vec![vec![1.0, 2.0, 80.0]], slope: 120.0 },
        Edit::RemoveRidge { pick: Pick::Name(s("K")) },
        Edit::AddIslet {
            name: s("I"),
            coast: vec![row(1.0, 2.0, "cliff", Some(30.0)), row(2.0, 2.0, "beach", None), row(1.5, 3.0, "dune", None)],
        },
        Edit::RemoveIslet { pick: Pick::Name(s("I")) },
        Edit::AddFlat { name: s("F"), x: 1.0, y: 2.0, inner: 0.2, outer: 0.6, level: 3.0 },
        Edit::RemoveFlat { pick: Pick::Name(s("F")) },
        Edit::AddLake { name: s("L"), level: 30.0, polygon: vec![vec![0.0, 0.0], vec![1.0, 0.0], vec![0.0, 1.0]] },
        Edit::RemoveLake { pick: Pick::Index(1) },
        Edit::SetExtent { min_x: -30.0, min_y: -14.0, max_x: 20.0, max_y: 26.0 },
        Edit::AddSector { road: s("R"), sector: SectorRow { from: 0.1, to: 0.3, surface: s("gravel"), name: Some(s("Strade")) } },
        Edit::RemoveSector { road: s("R"), index: 0 },
        Edit::River(RiverEdit::Add {
            name: s("W"),
            line: vec![vec![1.0, 2.0, 30.0], vec![2.0, 2.0, 30.0]],
            level_ground: true,
            settings: RiverSettings { kind: Some(s("canal")), flow: Some(Some(0.3)), ..Default::default() },
        }),
        Edit::River(RiverEdit::Set {
            river: s("W"),
            settings: RiverSettings {
                name: Some(s("V")),
                valley: Some(None),
                banks: Some(Some(BankArgs { freeboard: Some(2.0), sides: Some(s("left")), ..Default::default() })),
                ..Default::default()
            },
        }),
        Edit::River(RiverEdit::Remove { river: s("W") }),
        Edit::River(RiverEdit::MovePoint { river: s("W"), index: 0, x: 1.0, y: 2.0 }),
        Edit::River(RiverEdit::InsertPoint { river: s("W"), index: 1, x: 1.5, y: 2.0, level: Some(4.0), width: None }),
        Edit::River(RiverEdit::RemovePoint { river: s("W"), index: 1 }),
        Edit::River(RiverEdit::SetPoint { river: s("W"), index: 0, level: Some(3.0), width: Some(20.0) }),
        Edit::River(RiverEdit::AddStructure { river: s("W"), at: 0.5, kind: s("lock"), name: s("Sluis"), chamber: Some(vec![40.0, 7.0]) }),
        Edit::River(RiverEdit::RemoveStructure { river: s("W"), index: 0 }),
        Edit::River(RiverEdit::SetRoadBridge { road: s("R"), water: s("W"), kind: Some(s("bascule")), clearance: Some(2.0) }),
        Edit::River(RiverEdit::SetLakeOutflow { lake: Pick::Name(s("L")), river: None }),
        Edit::SetClimate { name: s("salt"), from: Some(s("canyon")), fields: vec![(s("aridity"), Json::num(0.9)), (s("conifer"), Json::array(vec![]))] },
        Edit::RemoveClimate { name: s("salt") },
        Edit::River(RiverEdit::SetLakeShore { lake: Pick::Index(0), natural: true }),
        Edit::AddTunnel { road: s("R"), from: 300.0, to: 900.0, style: s("masonry"), name: Some(s("T")) },
        Edit::SetTunnel { road: s("R"), index: 0, from: None, to: Some(950.0), style: None, name: None },
        Edit::RemoveTunnel { road: s("R"), index: 0 },
        map("set-lock", r#"{"coast": [2, 5], "real": "Golden Gate"}"#),
        map("roughen-coast", r#"{"from": 3, "to": 9, "amplitude": 200, "seed": 4}"#),
        map("grow-regions", r#"{"rules": [{"region": "X", "minHeight": 200, "aspect": "ne"}], "margin": 1}"#),
        map("add-range", r#"{"name": "Hills", "line": [[0, 0, 300], [3, 1, 400]], "spurs": 2, "seed": 2}"#),
        map("ria-bay", r#"{"from": 4, "to": 5, "head": [1, 2], "branches": 1, "kind": "beach"}"#),
        map("fjord", r#"{"name": "Fjord", "from": 4, "to": 5, "path": [[1, 2], [4, 2]], "width": 1, "arms": 1, "hanging": 0}"#),
        map("import-coast", r#"{"source": "osm:37.812,-122.535,37.835,-122.475", "window": "Golden Gate", "from": 3, "to": 9, "origin": [-122.5, 37.82], "at": [2, 3], "rotate": 30, "landmarks": [{"name": "Hawk Hill", "lon": -122.4994, "lat": 37.8262}]}"#),
        map("set-seabed", r#"{"mode": "blended"}"#),
        map("set-track", r#"{"road": "R", "track": "narrow", "gravel": "fine"}"#),
        map("set-crossing", r#"{"road": "R", "junction": "gate", "remove": false}"#),
        map("escarpment", r#"{"name": "Table", "line": [[0, 0], [3, 0]], "height": 200, "biome": "heath"}"#),
        map("badlands", r#"{"region": "Table", "canyons": 2, "spurs": 1, "tilt": 6, "tiltToward": 90, "dunes": 4, "wind": 45, "seed": 3}"#),
        map("clear-badlands", r#"{"region": "Table"}"#),
        map("remove-basin", r#"{"basin": "Fjord", "arms": false}"#),
    ];
    let made: BTreeSet<&str> = edits.iter().map(|e| e.command()).collect();
    let table: BTreeSet<&str> = commands::all().iter().filter(|c| c.kind == Kind::Edit).map(|c| c.name.as_str()).collect();
    assert_eq!(made, table);
    for edit in &edits {
        assert_eq!(&Edit::new(edit.command(), &edit.args()).unwrap(), edit, "{}", edit.command());
    }
    assert!(Edit::new("move-junction", &Json::parse(r#"{"junction": "a", "x": 1}"#).unwrap()).is_err());
    assert!(Edit::new("move-junction", &Json::parse(r#"{"junction": "a", "x": 1, "y": 2, "z": 3}"#).unwrap()).is_err());
}

fn map(command: &str, args: &str) -> Edit {
    Edit::new(command, &Json::parse(args).unwrap()).unwrap()
}
