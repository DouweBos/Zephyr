//! The placed models' commands (spec/composites/island-level.md, step 2): moved, turned, scaled, removed, added,
//! duplicated and locked by stable id, validated, undone exactly, and only the touched tiles change.
use island::instances::{self, Record};
use island::json::Json;
use island::tool::Tool;
use meshes::TileKey;
use serde_json::Value;
use std::collections::BTreeMap;
use std::path::PathBuf;

fn scratch(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("island-instances-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    let shipped = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json");
    std::fs::copy(shipped, dir.join("aeolia.json")).unwrap();
    dir
}

fn tool(dir: &std::path::Path) -> Tool {
    Tool::new(&dir.join("aeolia.json"), false, true).unwrap()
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

fn files(dir: &std::path::Path) -> BTreeMap<String, String> {
    let Ok(entries) = std::fs::read_dir(dir.join("aeolia-instances")) else { return BTreeMap::new() };
    entries.filter_map(|e| e.ok()).map(|e| (e.file_name().to_string_lossy().into_owned(), std::fs::read_to_string(e.path()).unwrap())).collect()
}

/// A house on Market Square, as the generator places it.
fn a_house(t: &mut Tool) -> Value {
    let found = ok(t, "instances", serde_json::json!({ "x": 0.0, "y": -2.5, "radius": 150, "model": "house-6" }));
    found["instances"][0].clone()
}

#[test]
fn a_generated_model_moves_turns_and_undoes_exactly() {
    let dir = scratch("move");
    let mut t = tool(&dir);
    let house = a_house(&mut t);
    let id = house["id"].as_str().unwrap().to_string();
    assert_eq!(house["source"], "bake");
    let (x, y) = (house["x"].as_f64().unwrap(), house["y"].as_f64().unwrap());

    let turned = ok(&mut t, "turn-instance", serde_json::json!({ "id": id, "yaw": 33 }));
    assert_eq!(turned["instance"]["yaw"], 33.0);
    let after_turn = files(&dir);
    assert_eq!(after_turn.len(), 1, "one tile's file: {after_turn:?}");

    // A short shift along the square, then undo puts the file back byte for byte.
    let moved = ok(&mut t, "move-instance", serde_json::json!({ "id": id, "x": x + 0.0003, "y": y }));
    assert_eq!(moved["instance"]["id"], Value::String(id.clone()));
    assert_eq!(moved["instance"]["yaw"], 33.0);
    ok(&mut t, "undo", serde_json::json!({}));
    assert_eq!(files(&dir), after_turn);
    ok(&mut t, "redo", serde_json::json!({}));
    assert_ne!(files(&dir), after_turn);
    ok(&mut t, "undo", serde_json::json!({}));
    let undone = ok(&mut t, "undo", serde_json::json!({}));
    assert_eq!(undone["undone"], "turn-instance");
    assert!(files(&dir).is_empty(), "undoing every edit leaves no records");
    let back = ok(&mut t, "show-instance", serde_json::json!({ "id": id }));
    assert_eq!(back["instance"], house);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn only_the_touched_tile_is_built_differently() {
    let dir = scratch("tile");
    let mut t = tool(&dir);
    let house = a_house(&mut t);
    let id = house["id"].as_str().unwrap();
    let tile = (house["tile"][0].as_i64().unwrap(), house["tile"][1].as_i64().unwrap());
    let w = t.world().unwrap();
    let build = |records: &instances::Records, key: TileKey| {
        let mut s = meshes::tiles::build(key, &w).scenery;
        instances::apply(&w, records, key, &mut s);
        s
    };
    let before = t.instances.store.records().clone();
    let (here, beside) = (TileKey::new(0, tile.0, tile.1), TileKey::new(0, tile.0 + 1, tile.1));
    let (here0, beside0) = (build(&before, here), build(&before, beside));
    let out = ok(&mut t, "remove-instance", serde_json::json!({ "id": id }));
    assert_eq!(out["tiles"], serde_json::json!([[tile.0, tile.1]]));
    let after = t.instances.store.records().clone();
    assert!(matches!(after.get(id), Some(Record::Removed(_))));
    let here1 = build(&after, here);
    assert_eq!(here1.instances.len() + 1, here0.instances.len());
    assert_eq!(build(&after, beside), beside0);
    // The far tiles draw the generator's own: records apply to the near ones only.
    let far = TileKey::new(2, tile.0.div_euclid(4), tile.1.div_euclid(4));
    let mut s = meshes::tiles::build(far, &w).scenery;
    let unedited = s.clone();
    instances::apply(&w, &after, far, &mut s);
    assert_eq!(s, unedited);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn placements_are_checked_against_land_roads_and_footprints() {
    let dir = scratch("check");
    let mut t = tool(&dir);
    let house = a_house(&mut t);
    let (x, y) = (house["x"].as_f64().unwrap(), house["y"].as_f64().unwrap());
    let sea = run(&mut t, "add-instance", serde_json::json!({ "model": "house-2", "x": 0.0, "y": 30.0 }));
    assert!(sea["error"].as_str().unwrap().contains("out at sea"), "{sea}");
    let on_house = run(&mut t, "add-instance", serde_json::json!({ "model": "house-2", "x": x, "y": y + 0.002 }));
    assert!(on_house["error"].as_str().unwrap().contains("overlaps"), "{on_house}");
    // Market Square's junction is on its roads.
    let on_road = run(&mut t, "add-instance", serde_json::json!({ "model": "broadleaf-0", "x": 0.0, "y": -2.5 }));
    assert!(on_road["error"].as_str().unwrap().contains("stands on"), "{on_road}");
    let unknown = run(&mut t, "add-instance", serde_json::json!({ "model": "spaceship-1", "x": 0.0, "y": 0.0 }));
    assert!(unknown["error"].as_str().unwrap().contains("no model"), "{unknown}");
    let big = run(&mut t, "scale-instance", serde_json::json!({ "id": house["id"], "scale": 9 }));
    assert!(big["error"].as_str().unwrap().contains("scale is"), "{big}");
    assert!(files(&dir).is_empty(), "failed edits save nothing");
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn models_are_added_duplicated_locked_and_removed_by_hand() {
    let dir = scratch("hand");
    let mut t = tool(&dir);
    let spot = ok(&mut t, "instances", serde_json::json!({ "x": -3.0, "y": 1.0, "radius": 200, "model": "broadleaf-0" }));
    let tree = spot["instances"][0].clone();
    let dup = ok(&mut t, "duplicate-instance", serde_json::json!({ "id": tree["id"] }));
    let copy = &dup["instance"];
    assert_eq!(copy["id"], "hand-1");
    assert_eq!((copy["source"].as_str(), copy["model"].as_str()), (Some("hand"), tree["model"].as_str()));
    ok(&mut t, "lock-instance", serde_json::json!({ "id": "hand-1" }));
    let refused = run(&mut t, "remove-instance", serde_json::json!({ "id": "hand-1" }));
    assert!(refused["error"].as_str().unwrap().contains("locked"), "{refused}");
    ok(&mut t, "lock-instance", serde_json::json!({ "id": "hand-1", "locked": false }));
    ok(&mut t, "remove-instance", serde_json::json!({ "id": "hand-1" }));
    assert!(files(&dir).is_empty(), "a hand-placed model removed leaves no record");
    let history = ok(&mut t, "history", serde_json::json!({}));
    let names: Vec<&str> = history["undo"].as_array().unwrap().iter().map(|e| e["command"].as_str().unwrap()).collect();
    assert_eq!(names, ["duplicate-instance", "lock-instance", "lock-instance", "remove-instance"]);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn design_and_instance_edits_undo_in_one_line() {
    let dir = scratch("order");
    let mut t = tool(&dir);
    let house = a_house(&mut t);
    ok(&mut t, "turn-instance", serde_json::json!({ "id": house["id"], "yaw": 10 }));
    ok(&mut t, "rename-junction", serde_json::json!({ "junction": "market", "name": "Market Place" }));
    assert_eq!(ok(&mut t, "undo", serde_json::json!({}))["undone"], "rename-junction");
    assert_eq!(ok(&mut t, "undo", serde_json::json!({}))["undone"], "turn-instance");
    assert_eq!(ok(&mut t, "redo", serde_json::json!({}))["redone"], "turn-instance");
    // A new edit drops what was left to redo in both.
    ok(&mut t, "turn-instance", serde_json::json!({ "id": house["id"], "yaw": 20 }));
    assert!(run(&mut t, "redo", serde_json::json!({}))["error"].as_str().unwrap().contains("nothing to redo"));
    let _ = std::fs::remove_dir_all(&dir);
}
