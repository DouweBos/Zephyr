//! import-coast (spec/composites/island-editor.md, Map tools): a real coastline from a recorded OpenStreetMap fixture,
//! never the network.
mod maps;
use island::edit::Edit;
use island::editor::Editor;
use island::json::Json;
use serde_json::{json, Value};

const BOX: &str = "osm:37.812,-122.535,37.835,-122.475";

fn fixture() -> String {
    format!("{}/../../tests/fixtures/coast", env!("CARGO_MANIFEST_DIR"))
}

fn square() -> Value {
    let mut pts = Vec::new();
    for (a, b) in [((-6.0, -6.0), (6.0, -6.0)), ((6.0, -6.0), (6.0, 6.0)), ((6.0, 6.0), (-6.0, 6.0)), ((-6.0, 6.0), (-6.0, -6.0))] {
        for k in 0..8 {
            let t = k as f64 / 8.0;
            pts.push(json!([a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, "beach"]));
        }
    }
    maps::design(pts, maps::wedges())
}

fn args(source: &str, landmarks: Value) -> Json {
    let a = json!({"source": source, "cache": fixture(), "window": "Golden Gate", "from": 9, "to": 14, "origin": [-122.505, 37.8235],
        "at": [6.6, -0.75], "rotate": 90, "kind": "cliff", "landmarks": landmarks});
    Json::parse(&a.to_string()).unwrap()
}

fn run(a: &Json) -> Result<Value, String> {
    let mut e = Editor::new(&serde_json::to_string_pretty(&square()).unwrap(), None).unwrap();
    e.apply(&Edit::new("import-coast", a)?)?;
    Ok(e.document.to_serde())
}

fn on_land(coast: &[Value], p: (f64, f64)) -> bool {
    let ring: Vec<Vec<f64>> = coast.iter().map(|q| vec![q[0].as_f64().unwrap(), q[1].as_f64().unwrap()]).collect();
    island::lookup::contains(&ring, p.0, p.1)
}

#[test]
fn a_real_coast_is_spliced_in_turned_and_marked_real() {
    let hawk_hill = json!([{"name": "Hawk Hill", "lon": -122.4994, "lat": 37.8262}]);
    let doc = run(&args(BOX, hawk_hill.clone())).unwrap();
    let coast = doc["coast"].as_array().unwrap();
    let new: Vec<&Value> = coast.iter().filter(|p| p.as_array().unwrap().last().unwrap().get("real").is_some()).collect();
    assert!(new.len() > 50, "{}", new.len());
    assert!(new.iter().all(|p| p[2] == "cliff" && p[4] == json!({"real": "Golden Gate"})));
    // Turned a quarter anticlockwise round its origin: the strait's west end, Point Bonita, lands south of it.
    let south = new.iter().map(|p| p[1].as_f64().unwrap()).fold(f64::MAX, f64::min);
    let north = new.iter().map(|p| p[1].as_f64().unwrap()).fold(f64::MIN, f64::max);
    assert!(south < -2.5 && north > 1.2, "{south} {north}");
    assert!(new.iter().all(|p| (5.3..=8.5).contains(&p[0].as_f64().unwrap())));
    // Hawk Hill sits on land 2.1 km east and 0.3 km north of the origin: after the turn, west and north of it.
    assert!(on_land(coast, (6.6 - 0.3, -0.75 + 0.5)));
    // The same GeoJSON as a file splices the same coast.
    let file = format!("{}/osm-37.812_-122.535_37.835_-122.475.geojson", fixture());
    assert_eq!(run(&args(&file, hawk_hill)).unwrap(), doc);
    // Real points are locked.
    let mut e = Editor::new(&serde_json::to_string_pretty(&doc).unwrap(), None).unwrap();
    let i = coast.iter().position(|p| p == new[10]).unwrap();
    let err = e.apply(&Edit::new("move-coast-point", &Json::parse(&format!(r#"{{"index": {i}, "x": 7, "y": 0}}"#)).unwrap()).unwrap()).unwrap_err();
    assert!(err.contains("locked"), "{err}");
}

#[test]
fn a_splice_that_drops_real_land_is_refused() {
    // A landmark out in the strait, as a splice onto the wrong points would leave one.
    let strait = json!([{"name": "Hawk Hill", "lon": -122.4994, "lat": 37.8262}, {"name": "Mile Rock", "lon": -122.51, "lat": 37.8135}]);
    let err = run(&args(BOX, strait)).unwrap_err();
    assert!(err.contains("Mile Rock") && !err.contains("Hawk Hill,") && err.contains("sea"), "{err}");
    let mut bad = args(BOX, json!([]));
    bad.put("source", Json::str("osm:38,-122,37,-121"));
    assert!(Edit::new("import-coast", &bad).is_err());
    bad.put("source", Json::str("/nonexistent.geojson"));
    assert!(run(&bad).unwrap_err().contains("can't read"));
}

#[test]
fn overpass_ways_are_cut_to_the_box() {
    let raw = r#"{"elements": [{"id": 1, "geometry": [{"lat": 0.5, "lon": 0.5}, {"lat": 0.6, "lon": 0.6}, {"lat": 2, "lon": 2}, {"lat": 0.7, "lon": 0.7}, {"lat": 0.8, "lon": 0.8}]}]}"#;
    let out: Value = serde_json::from_str(&island::map_import::overpass_to_geojson(raw, [0.0, 0.0, 1.0, 1.0]).unwrap()).unwrap();
    let lines: Vec<&Value> = out["features"].as_array().unwrap().iter().map(|f| &f["geometry"]["coordinates"]).collect();
    assert_eq!(lines, [&json!([[0.5, 0.5], [0.6, 0.6]]), &json!([[0.7, 0.7], [0.8, 0.8]])]);
}
