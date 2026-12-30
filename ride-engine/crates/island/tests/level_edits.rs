//! Placed models and junction pieces edited in the baked level's own files (spec/composites/island-level.md, step 2):
//! level ids, baked models retired where the generator put them, far twins following, undo restoring the files
//! exactly, re-bakes keeping the edits, and design edits re-baking the tiles round them.
use island::json::Json;
use island::tool::Tool;
use level::LevelDir;
use meshes::{TileKey, World};
use serde_json::{Value, json};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

const TILE: (i64, i64) = (0, -3);
/// A level tile of the Downs' hedged fields, where the level scatters hedge shrubs.
const FIELDS: (i64, i64) = (-4, 0);

fn shipped() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json")
}

fn plain_world(design: &Path) -> World {
    World::from_design(&std::fs::read_to_string(design).unwrap(), &[]).unwrap()
}

/// One level tile east of Market Square and one of the Downs, baked once a run (in one folder for every run) and copied for each test.
fn baked() -> &'static Path {
    static DIR: OnceLock<PathBuf> = OnceLock::new();
    DIR.get_or_init(|| {
        let dir = std::env::temp_dir().join("island-level-edits-baked");
        let _ = std::fs::remove_dir_all(&dir);
        meshes::baked::bake::bake(&plain_world(&shipped()), &LevelDir::new(&dir), "aeolia", Some(&[TILE, FIELDS])).unwrap();
        dir
    })
}

fn copy(from: &Path, to: &Path) {
    std::fs::create_dir_all(to).unwrap();
    for e in std::fs::read_dir(from).unwrap().flatten() {
        let target = to.join(e.file_name());
        if e.file_type().unwrap().is_dir() { copy(&e.path(), &target) } else { std::fs::copy(e.path(), target).map(|_| ()).unwrap() }
    }
}

fn scratch(name: &str) -> (PathBuf, Tool) {
    let dir = std::env::temp_dir().join(format!("island-level-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::copy(shipped(), dir.join("aeolia.json")).unwrap();
    copy(baked(), &dir.join("level"));
    let mut t = Tool::new(&dir.join("aeolia.json"), false, true).unwrap();
    t.set_level(Some(dir.join("level")));
    (dir, t)
}

fn run(t: &mut Tool, name: &str, args: Value) -> Value {
    let out = t.run(name, &Json::parse(&args.to_string()).unwrap(), false);
    serde_json::from_str(&out.json.compact()).unwrap()
}

fn ok(t: &mut Tool, name: &str, args: Value) -> Value {
    let out = run(t, name, args.clone());
    assert!(out.get("error").is_none() && out["ok"] != Value::Bool(false), "{name} {args}: {out}");
    out
}

fn files(dir: &Path) -> BTreeMap<String, String> {
    let read = |d: PathBuf| std::fs::read_dir(d).into_iter().flatten().flatten();
    read(dir.join("level/instances")).map(|e| (e.file_name().to_string_lossy().into_owned(), std::fs::read_to_string(e.path()).unwrap())).collect()
}

/// A baked house east of the square, inside the baked tile.
fn a_house(t: &mut Tool) -> Value {
    let found = ok(t, "instances", json!({ "x": 0.12, "y": -2.5, "radius": 120 }));
    let list = found["instances"].as_array().unwrap();
    list.iter().find(|i| i["model"].as_str().unwrap().starts_with("house-") && i["x"].as_f64().unwrap() > 0.01).cloned().expect("a house")
}

fn lines_with<'a>(files: &'a BTreeMap<String, String>, id: &str) -> Vec<&'a str> {
    // A baked line's id follows from its tile and place, so each line is read to find it.
    let id_of = |l: &str| level::InstanceTile::parse(0, 0, l).ok().and_then(|t| t.instances.into_iter().next()).map(|i| i.id);
    files.values().flat_map(|t| t.lines()).filter(|l| id_of(l).as_deref() == Some(id)).collect()
}

/// The placements a tile of the edited level draws near `x`, `y` (metres) of `kind`.
fn drawn_near(t: &mut Tool, key: TileKey, kind: u8, x: f64, y: f64) -> usize {
    let w = t.world().unwrap();
    let scenery = w.level.as_ref().unwrap().scenery(key, &w).unwrap();
    scenery.instances.iter().filter(|i| i.kind as u8 == kind && (i.transform.cols[3].x as f64 - x).abs() < 0.5 && (-i.transform.cols[3].z as f64 - y).abs() < 0.5).count()
}

#[test]
fn a_baked_model_is_edited_in_the_level_files_and_undone_exactly() {
    let (dir, mut t) = scratch("edit");
    let house = a_house(&mut t);
    let id = house["id"].as_str().unwrap().to_string();
    assert!(id.starts_with("b0.") || id.starts_with("b1."), "a level id: {id}");
    assert_eq!(house["level"], true);
    let before = files(&dir);

    // Its first edit makes it the author's: a new hand-placed id, the baked line retired where it stood.
    let turned = ok(&mut t, "turn-instance", json!({ "id": id, "yaw": 33 }));
    let new_id = turned["instance"]["id"].as_str().unwrap().to_string();
    assert!(new_id.starts_with("h.0.-3."), "{new_id}");
    assert_eq!(turned["instance"]["source"], "hand");
    assert_eq!(turned["instance"]["yaw"], 33.0);
    let after = files(&dir);
    let retired = lines_with(&after, &id);
    assert_eq!(retired.len(), 1);
    assert!(retired[0].contains("\"levels\":[]") && retired[0].contains("\"locked\":true"), "{}", retired[0]);
    assert!(run(&mut t, "show-instance", json!({ "id": id }))["error"].as_str().unwrap().contains("removed"));
    assert_eq!(turned["files"].as_array().unwrap().iter().filter(|f| f.as_str().unwrap().starts_with("level:")).count(), 1, "{turned}");

    // Later edits change it in place.
    let (x, y) = (turned["instance"]["x"].as_f64().unwrap(), turned["instance"]["y"].as_f64().unwrap());
    let moved = ok(&mut t, "move-instance", json!({ "id": new_id, "x": x + 0.0003, "y": y }));
    assert_eq!(moved["instance"]["id"], Value::String(new_id.clone()));
    assert_eq!(moved["instance"]["yaw"], 33.0);
    assert_eq!(lines_with(&files(&dir), &new_id).len(), 1);

    ok(&mut t, "undo", json!({}));
    assert_eq!(files(&dir), after);
    ok(&mut t, "undo", json!({}));
    assert_eq!(files(&dir), before, "undo puts the level's files back byte for byte");
    assert_eq!(ok(&mut t, "show-instance", json!({ "id": id }))["instance"], house);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn a_removed_house_stays_gone_near_and_far_and_after_a_rebake() {
    let (dir, mut t) = scratch("remove");
    let house = a_house(&mut t);
    let id = house["id"].as_str().unwrap();
    let (x, y) = (house["x"].as_f64().unwrap() * 1000.0, house["y"].as_f64().unwrap() * 1000.0);
    let near = TileKey::new(1, (x / 256.0).floor() as i64, (y / 256.0).floor() as i64);
    let far = TileKey::new(2, TILE.0, TILE.1);
    let (house_kind, far_kind) = (meshes::scenery::SceneryKind::House as u8, meshes::scenery::SceneryKind::FarHouse as u8);
    assert_eq!(drawn_near(&mut t, near, house_kind, x, y), 1);
    let far_before = drawn_near(&mut t, far, far_kind, x, y);
    assert_eq!(far_before, 1, "the far tile draws its far house");

    let removed = ok(&mut t, "remove-instance", json!({ "id": id }));
    assert!(removed["tiles"].as_array().unwrap().contains(&json!([near.x, near.y])));
    assert_eq!(drawn_near(&mut t, near, house_kind, x, y), 0);
    assert_eq!(drawn_near(&mut t, far, far_kind, x, y), 0, "the far house goes with it");

    // A hand-placed tree out in the fields and a locked house survive the re-bake too.
    let tree = ok(&mut t, "add-instance", json!({ "model": "broadleaf-0", "x": 0.6, "y": -2.2 }));
    let tree_id = tree["instance"]["id"].as_str().unwrap().to_string();
    meshes::baked::bake::bake(&plain_world(&dir.join("aeolia.json")), &LevelDir::new(dir.join("level")), "aeolia", Some(&[TILE, FIELDS])).unwrap();
    t.set_level(Some(dir.join("level")));
    assert_eq!(drawn_near(&mut t, near, house_kind, x, y), 0, "a re-bake doesn't put it back");
    assert_eq!(drawn_near(&mut t, far, far_kind, x, y), 0);
    assert_eq!(ok(&mut t, "show-instance", json!({ "id": tree_id }))["instance"]["source"], "hand");
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn a_junction_piece_is_named_rebuilt_and_undone() {
    let (dir, mut t) = scratch("junction");
    let piece = ok(&mut t, "junction-piece", json!({ "x": 0.0, "y": -2.5 }));
    assert_eq!(piece["junction"]["id"], "market");
    assert_eq!(piece["named"], false);
    let current = piece["kind"].as_str().unwrap().to_string();
    let other = piece["kinds"].as_array().unwrap().iter().filter_map(|k| k.as_str()).find(|k| *k != current).expect("another piece fits").to_string();
    let roads_before = std::fs::read_to_string(dir.join("level/roads.json")).unwrap();

    let set = ok(&mut t, "set-junction-piece", json!({ "junction": "market", "kind": other }));
    assert!(!set["tiles"].as_array().unwrap().is_empty());
    let now = ok(&mut t, "junction-piece", json!({ "junction": "market" }));
    assert_eq!((now["kind"].as_str(), now["named"].as_bool()), (Some(other.as_str()), Some(true)));
    let roads = LevelDir::new(dir.join("level")).roads().unwrap();
    assert_eq!(roads.pieces.unwrap()["junctions"][0]["kind"], Value::String(other.clone()));
    let w = t.world().unwrap();
    assert_eq!(meshes::pieces::junctions(&w).iter().find(|p| p.junction == "market").map(|p| serde_json::to_value(p.kind).unwrap()), Some(json!(other)));

    assert!(run(&mut t, "set-junction-piece", json!({ "junction": "market", "kind": "through" }))["error"].as_str().unwrap().contains("doesn't fit"));
    ok(&mut t, "undo", json!({}));
    assert_eq!(std::fs::read_to_string(dir.join("level/roads.json")).unwrap(), roads_before);
    assert_eq!(ok(&mut t, "junction-piece", json!({ "junction": "market" }))["kind"], Value::String(current));
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn a_design_edit_rebakes_the_tiles_round_it_keeping_the_authors_edits() {
    let (dir, mut t) = scratch("rebake");
    let house = a_house(&mut t);
    let (x, y) = (house["x"].as_f64().unwrap() * 1000.0, house["y"].as_f64().unwrap() * 1000.0);
    ok(&mut t, "remove-instance", json!({ "id": house["id"] }));
    ok(&mut t, "set-junction-piece", json!({ "junction": "market", "kind": "miniRoundabout" }));
    let manifest_before = std::fs::read_to_string(dir.join("level/level.json")).unwrap();

    let renamed = ok(&mut t, "rename-junction", json!({ "junction": "market", "name": "Corn Market" }));
    assert!(renamed["rebaked"].as_f64().unwrap() >= 4.0, "{renamed}");
    let level = LevelDir::new(dir.join("level"));
    let m = level.manifest().unwrap();
    assert_eq!(m.class(-1, -3), Some(level::TileClass::Level), "the tiles round the square are baked now");
    assert_ne!(std::fs::read_to_string(dir.join("level/level.json")).unwrap(), manifest_before);
    let near = TileKey::new(1, (x / 256.0).floor() as i64, (y / 256.0).floor() as i64);
    assert_eq!(drawn_near(&mut t, near, meshes::scenery::SceneryKind::House as u8, x, y), 0, "the removed house stays removed");
    assert!(level.roads().unwrap().pieces.is_some(), "the named piece outlives the bake");
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn a_partial_bake_leaves_the_tiles_beside_it_as_they_were() {
    let (dir, _t) = scratch("partial");
    let own = |text: &str| -> Vec<String> {
        text.lines().filter(|l| serde_json::from_str::<Value>(l).unwrap()["tile"][0].as_i64().is_some_and(|x| x >= 0)).map(String::from).collect()
    };
    let file = dir.join("level/instances/0_-3.jsonl");
    let before = own(&std::fs::read_to_string(&file).unwrap());
    meshes::baked::bake::bake(&plain_world(&dir.join("aeolia.json")), &LevelDir::new(dir.join("level")), "aeolia", Some(&[(-1, -3)])).unwrap();
    assert_eq!(own(&std::fs::read_to_string(&file).unwrap()), before, "the east tile's own bakes are kept");
    let m = LevelDir::new(dir.join("level")).manifest().unwrap();
    assert_eq!((m.class(0, -3), m.class(-1, -3)), (Some(level::TileClass::Level), Some(level::TileClass::Level)));
    let _ = std::fs::remove_dir_all(&dir);
}

fn cover_files(dir: &Path) -> BTreeMap<String, Vec<u8>> {
    let read = std::fs::read_dir(dir.join("level/cover")).into_iter().flatten().flatten();
    read.map(|e| (e.file_name().to_string_lossy().into_owned(), std::fs::read(e.path()).unwrap())).collect()
}

/// A piece of clutter the level scatters in the baked tile, as the instance queries list it.
fn scattered(t: &mut Tool) -> Value {
    for (x, y) in [(-3.5, 0.5), (-3.3, 0.3), (-3.7, 0.7)] {
        let found = ok(t, "instances", json!({ "x": x, "y": y, "radius": 300 }));
        if let Some(i) = found["instances"].as_array().unwrap().iter().find(|i| i["source"] == "scatter") {
            return i.clone();
        }
    }
    panic!("no scattered clutter in the Downs' tile")
}

#[test]
fn scattered_clutter_is_removed_kept_clear_and_undone_exactly() {
    let (dir, mut t) = scratch("scatter");
    let piece = scattered(&mut t);
    let id = piece["id"].as_str().unwrap().to_string();
    assert!(id.starts_with("s0.") || id.starts_with("s1."), "a scattered id: {id}");
    let (before, cover_before) = (files(&dir), cover_files(&dir));
    let near = |t: &mut Tool| ok(t, "instances", json!({ "x": piece["x"], "y": piece["y"], "radius": 1 }))["instances"].as_array().unwrap().iter().any(|i| i["id"] == piece["id"]);

    // Removed, a retired line keeps its spot, and the scatter grows nothing there again.
    ok(&mut t, "remove-instance", json!({ "id": id }));
    let now = files(&dir);
    let retired = lines_with(&now, &id);
    assert_eq!(retired.len(), 1);
    assert!(retired[0].contains("\"levels\":[]") && retired[0].contains("\"source\":\"scatter\""), "{}", retired[0]);
    assert!(!near(&mut t), "the removed piece is gone");
    ok(&mut t, "undo", json!({}));
    assert_eq!(files(&dir), before, "undo puts the instance files back byte for byte");
    assert!(near(&mut t));

    // Kept clear by painting the cover: gone, and undo restores the cover file exactly.
    let painted = ok(&mut t, "paint-cover", json!({ "x": piece["x"], "y": piece["y"], "radius": 6, "keepClear": true }));
    assert!(painted["points"].as_u64().unwrap() > 0);
    assert!(!near(&mut t), "kept clear");
    assert_eq!(ok(&mut t, "cover-at", json!({ "x": piece["x"], "y": piece["y"] }))["keepClear"], true);
    ok(&mut t, "undo", json!({}));
    assert_eq!(cover_files(&dir), cover_before, "undo puts the cover back byte for byte");
    assert!(near(&mut t));

    // Moved, it becomes the author's under a hand-placed id.
    let moved = ok(&mut t, "move-instance", json!({ "id": id, "x": piece["x"].as_f64().unwrap() + 0.002, "y": piece["y"] }));
    assert!(moved["instance"]["id"].as_str().unwrap().starts_with("h."), "{moved}");
    assert_eq!(moved["instance"]["source"], "hand");
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn painted_cover_outlives_a_rebake_of_its_tile() {
    let (dir, mut t) = scratch("painted");
    let class_at = |t: &mut Tool, x: f64, y: f64| ok(t, "cover-at", json!({ "x": x, "y": y }));
    let (x, y) = (-3.5, 0.5);
    let generated = class_at(&mut t, x, y)["class"].as_str().unwrap().to_string();
    let painted = if generated == "heath" { "dunes" } else { "heath" };
    ok(&mut t, "paint-cover", json!({ "x": x, "y": y, "radius": 12, "class": painted }));
    ok(&mut t, "paint-cover", json!({ "x": x + 0.1, "y": y, "radius": 12, "keepClear": true }));
    let beside = class_at(&mut t, x + 0.05, y);

    meshes::baked::bake::bake(&plain_world(&dir.join("aeolia.json")), &LevelDir::new(dir.join("level")), "aeolia", Some(&[FIELDS])).unwrap();
    let mut t = Tool::new(&dir.join("aeolia.json"), false, true).unwrap();
    t.set_level(Some(dir.join("level")));
    assert_eq!(class_at(&mut t, x, y)["class"], painted, "the painted class outlives the bake");
    assert_eq!(class_at(&mut t, x + 0.1, y)["keepClear"], true, "the ground kept clear stays clear");
    assert_eq!(class_at(&mut t, x + 0.05, y), beside, "the generator's cover between them is baked as before");
    let _ = std::fs::remove_dir_all(&dir);
}
