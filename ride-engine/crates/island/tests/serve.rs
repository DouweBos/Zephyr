//! The island editor app's server (spec/composites/island-editor-app.md), driven through its request handler on a
//! copy of the design. `ZEPHYR_ISLAND_DESIGN` picks another design to copy than the repository's.
use island::json::Json;
use island::serve::api::handle;
use island::serve::http::{Request, Response};
use island::serve::State;
use island::tool::Tool;
use serde_json::Value;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;

const RESOURCES: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");

/// A fresh copy of the design with the climbs beside it, as the repository lays them out.
fn fixture() -> PathBuf {
    static N: AtomicUsize = AtomicUsize::new(0);
    let source = std::env::var("ZEPHYR_ISLAND_DESIGN").map(PathBuf::from).unwrap_or_else(|_| Path::new(RESOURCES).join("Aeolia/aeolia.json"));
    let root = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("island-serve-{}", N.fetch_add(1, Ordering::SeqCst)));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(root.join("Aeolia")).unwrap();
    std::fs::create_dir_all(root.join("Climbs")).unwrap();
    for e in std::fs::read_dir(Path::new(RESOURCES).join("Climbs")).unwrap() {
        let p = e.unwrap().path();
        std::fs::copy(&p, root.join("Climbs").join(p.file_name().unwrap())).unwrap();
    }
    let design = root.join("Aeolia/aeolia.json");
    std::fs::copy(source, &design).unwrap();
    design
}

fn state() -> (State, PathBuf) {
    let design = fixture();
    (State::new(&design, true).unwrap(), design)
}

fn json(response: Response) -> Value {
    serde_json::from_slice(&response.into_bytes()).unwrap()
}

fn header(response: &Response, key: &str) -> String {
    response.headers.iter().find(|(k, _)| k == key).map(|(_, v)| v.clone()).unwrap_or_default()
}

/// A junction's id and a move of it 50 m east.
fn junction_move(design: &Path) -> String {
    let doc: Value = serde_json::from_str(&std::fs::read_to_string(design).unwrap()).unwrap();
    let j = &doc["junctions"][3];
    format!(r#"{{"junction":"{}","x":{},"y":{}}}"#, j["id"].as_str().unwrap(), j["x"].as_f64().unwrap() + 0.05, j["y"].as_f64().unwrap())
}

fn without_saved(mut v: Value) -> Value {
    v.as_object_mut().unwrap().remove("saved");
    v
}

#[test]
fn commands_answer_as_the_cli_does() {
    let (state, design) = state();
    let opened = std::fs::read_to_string(&design).unwrap();
    let args = junction_move(&design);
    let answer = json(handle(&state, &Request::post("/api/run", &format!(r#"{{"command":"move-junction","args":{args}}}"#))));
    let other = fixture();
    let mut tool = Tool::new(&other, false, true).unwrap();
    let cli = tool.run("move-junction", &Json::parse(&args).unwrap(), false);
    assert_eq!(without_saved(answer.clone()), without_saved(cli.json.to_serde()));
    assert_eq!(answer["ok"], Value::Bool(true));
    assert_eq!(std::fs::read_to_string(&design).unwrap(), std::fs::read_to_string(&other).unwrap());
    assert_ne!(std::fs::read_to_string(&design).unwrap(), opened);
    let undone = json(handle(&state, &Request::post("/api/run", r#"{"command":"undo"}"#)));
    assert_eq!(undone["undone"], Value::from("move-junction"));
    assert_eq!(std::fs::read_to_string(&design).unwrap(), opened);
}

#[test]
fn the_tools_are_the_command_table() {
    let (state, _) = state();
    let tools = handle(&state, &Request::get("/api/tools")).into_bytes();
    assert_eq!(String::from_utf8(tools).unwrap(), Json::array(island::mcp::tools()).compact());
}

#[test]
fn tiles_stream_round_a_point() {
    let (state, _) = state();
    let world = state.world().unwrap();
    let wanted = meshes::tiles::TileKey::wanted(&world, 0.0, 0.0);
    let tiles = |body: &str| zwl::messages(&handle(&state, &Request::post("/api/world/tiles", body)).into_bytes()).unwrap();
    let first = tiles(r#"{"x":0,"y":0,"have":[]}"#);
    let sent: Vec<(u8, i32, i32)> = first.iter().filter_map(|m| if let zwl::Message::Tile(t) = m { Some((t.key.level, t.key.x, t.key.y)) } else { None }).collect();
    assert!(!sent.is_empty());
    assert!(sent.iter().all(|(l, x, y)| wanted.iter().any(|k| k.level == *l as usize && k.x == *x as i64 && k.y == *y as i64)));
    let had = sent[0];
    let body = format!(r#"{{"x":0,"y":0,"have":[[{},{},{}],[0,999,999]]}}"#, had.0, had.1, had.2);
    let again = tiles(&body);
    let removed: Vec<_> = again.iter().filter_map(|m| if let zwl::Message::TileRemove(k) = m { Some((k.x, k.y)) } else { None }).collect();
    assert_eq!(removed, vec![(999, 999)]);
    let resent: Vec<_> = again.iter().filter_map(|m| if let zwl::Message::Tile(t) = m { Some((t.key.level, t.key.x, t.key.y)) } else { None }).collect();
    assert!(!resent.contains(&had), "a tile the page has isn't sent again");
    assert_eq!(resent.len(), sent.len() - 1);
}

#[test]
fn an_edit_rebuilds_the_world() {
    let (state, design) = state();
    let before = state.world().unwrap();
    assert!(Arc::ptr_eq(&before, &state.world().unwrap()), "kept while the design is unchanged");
    let args = junction_move(&design);
    handle(&state, &Request::post("/api/run", &format!(r#"{{"command":"move-junction","args":{args}}}"#)));
    let after = state.world().unwrap();
    assert!(!Arc::ptr_eq(&before, &after));
    let rebuilt = zwl::messages(&handle(&state, &Request::post("/api/world/tiles", r#"{"x":0,"y":0,"have":[],"rebuild":true}"#)).into_bytes()).unwrap();
    assert!(rebuilt.iter().any(|m| matches!(m, zwl::Message::LandCover(_))), "a rebuild repaints the regions");
    assert!(rebuilt.iter().any(|m| matches!(m, zwl::Message::Tile(_))));
}

#[test]
fn an_instance_edit_rebuilds_only_its_tile() {
    let (state, _) = state();
    let run = |command: &str, args: Value| json(handle(&state, &Request::post("/api/run", &serde_json::json!({ "command": command, "args": args }).to_string())));
    let house = run("instance-at", serde_json::json!({ "x": -0.0292, "y": -2.5066, "radius": 40 }))["instance"].clone();
    let removed = run("remove-instance", serde_json::json!({ "id": house["id"] }));
    let tile = (removed["tiles"][0][0].as_i64().unwrap(), removed["tiles"][0][1].as_i64().unwrap());
    let (x, y) = (house["x"].as_f64().unwrap() * 1000.0, house["y"].as_f64().unwrap() * 1000.0);
    let world = state.world().unwrap();
    let wanted = meshes::tiles::TileKey::wanted(&world, x, y);
    let have: Vec<[i64; 3]> = wanted.iter().filter(|k| !(k.level == 0 && (k.x, k.y) == tile)).map(|k| [k.level as i64, k.x, k.y]).collect();
    let body = serde_json::json!({ "x": x, "y": y, "have": have }).to_string();
    let sent = zwl::messages(&handle(&state, &Request::post("/api/world/tiles", &body)).into_bytes()).unwrap();
    let tiles: Vec<&zwl::Tile> = sent.iter().filter_map(|m| if let zwl::Message::Tile(t) = m { Some(t) } else { None }).collect();
    assert_eq!(tiles.len(), 1, "only the touched tile comes again");
    let (hx, hz) = (x as f32, -y as f32);
    assert!(!tiles[0].instances.iter().any(|i| i.kind == 5 && (i.transform.origin[0] - hx).abs() < 0.05 && (i.transform.origin[2] - hz).abs() < 0.05), "the house is gone from it");
    assert_eq!(json(handle(&state, &Request::get("/api/design")))["undo"], "remove-instance");
}

#[test]
fn every_model_is_catalogued() {
    let (state, _) = state();
    let list = json(handle(&state, &Request::get("/api/models")));
    let models = list["models"].as_array().unwrap();
    assert!(models.iter().all(|m| m["source"] != "code"), "no model is built in code");
    let catalog = island::assets::catalog::Catalog::new(&state.world_folder());
    assert!(!catalog.assets.is_empty());
    for asset in &catalog.assets {
        let m = models.iter().find(|m| m["id"] == asset.id.as_str()).unwrap_or_else(|| panic!("{} listed", asset.id));
        assert!(["ok", "warning", "error"].contains(&m["verdict"].as_str().unwrap()), "{}", asset.id);
    }
}

#[test]
fn a_model_streams_its_levels() {
    let (state, _) = state();
    let tree = handle(&state, &Request::get("/api/models/stream?id=trees/broadleaf_0"));
    let layout: Value = serde_json::from_str(&header(&tree, "X-Layout")).unwrap();
    let messages = zwl::messages(&tree.into_bytes()).unwrap();
    let riders: Vec<&zwl::Rider> = messages.iter().filter_map(|m| if let zwl::Message::Rider(r) = m { Some(r) } else { None }).collect();
    assert_eq!(riders.len(), layout.as_array().unwrap().len());
    assert!(riders.len() >= 2, "near and mid side by side");
    assert!(riders.iter().all(|r| r.pieces[0].len() >= 2), "a surface per material");
    assert_ne!(riders[0].pieces[0][0].color, riders[0].pieces[0][1].color, "bark and leaves in their own colours");
    let frame = messages.iter().find_map(|m| if let zwl::Message::Frame(f) = m { Some(f) } else { None }).unwrap();
    assert_eq!(frame.riders.len(), riders.len());

    let house = handle(&state, &Request::get("/api/models/stream?id=buildings/town_stepped_cafe"));
    let layout: Value = serde_json::from_str(&header(&house, "X-Layout")).unwrap();
    let labels: Vec<&str> = layout.as_array().unwrap().iter().map(|p| p["label"].as_str().unwrap()).collect();
    assert_eq!(labels, ["near", "mid", "far"], "a town house's levels side by side");
}

#[test]
fn the_map_is_the_render_command() {
    let (state, _) = state();
    let map = handle(&state, &Request::get("/api/map.png?size=300&center=0,0&span=4"));
    let view: Vec<f64> = serde_json::from_str(&header(&map, "X-View")).unwrap();
    assert_eq!(view.len(), 4);
    assert!((view[2] - view[0] - 4.0).abs() < 1e-9);
    assert_eq!(&map.into_bytes()[1..4], b"PNG");
}

#[test]
fn a_change_on_disk_is_reloaded() {
    let (state, design) = state();
    assert!(!state.reload_if_changed_on_disk());
    let args = junction_move(&design);
    Tool::new(&design, false, true).unwrap().run("move-junction", &Json::parse(&args).unwrap(), false);
    assert!(state.reload_if_changed_on_disk());
    let doc = json(handle(&state, &Request::get("/api/design")));
    let moved: Value = serde_json::from_str(&args).unwrap();
    assert_eq!(doc["document"]["junctions"][3]["x"], moved["x"]);
}

#[test]
fn files_stay_inside_their_folders() {
    let (state, _) = state();
    assert_eq!(handle(&state, &Request::get("/index.html")).status, 200);
    for path in ["/../Cargo.toml", "/pkg/../../Cargo.toml", "/assets/../tools/fetch_assets.py", "/%2e%2e/Cargo.toml"] {
        assert_eq!(handle(&state, &Request::get(path)).status, 404, "{path}");
    }
}
