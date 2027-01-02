//! The map-shaping edits (spec/composites/island-editor.md, Map tools), each on a test island.
mod maps;
use island::edit::Edit;
use island::editor::Editor;
use island::json::Json;
use serde_json::{json, Value};

fn edit(command: &str, args: &str) -> Edit {
    Edit::new(command, &Json::parse(args).unwrap()).unwrap()
}

fn open(doc: &Value) -> Editor {
    Editor::new(&serde_json::to_string_pretty(doc).unwrap(), None).unwrap()
}

/// Numbers as floats, so a point written back compares equal to the one given.
fn norm(v: Value) -> Value {
    match v {
        Value::Number(n) => json!(n.as_f64().unwrap()),
        Value::Array(a) => Value::Array(a.into_iter().map(norm).collect()),
        Value::Object(o) => Value::Object(o.into_iter().map(|(k, v)| (k, norm(v))).collect()),
        v => v,
    }
}

fn doc(e: &Editor) -> Value {
    norm(e.document.to_serde())
}

/// A 12 km square: beach south, cliffs east, dunes north with a real point, a dyke west.
fn square() -> Value {
    let mut pts = Vec::new();
    for (a, b, kind) in [((-6.0, -6.0), (6.0, -6.0), "beach"), ((6.0, -6.0), (6.0, 6.0), "cliff"), ((6.0, 6.0), (-6.0, 6.0), "dune"), ((-6.0, 6.0), (-6.0, -6.0), "dyke")] {
        for k in 0..8 {
            let t = k as f64 / 8.0;
            let mut p = json!([a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, kind]);
            if kind == "cliff" {
                p.as_array_mut().unwrap().push(json!(40));
            }
            pts.push(p);
        }
    }
    pts[20].as_array_mut().unwrap().push(json!({"real": "Test Harbour"}));
    norm(maps::design(pts, maps::wedges()))
}

#[test]
fn roughen_coast_breaks_up_straight_shores_but_not_dykes_or_real_points() {
    let before = square();
    assert!(!maps::errors(&maps::lint(&before), "straight-coast").is_empty());
    let mut e = open(&before);
    e.apply(&edit("roughen-coast", r#"{"from": 0, "to": 31, "amplitude": 250, "step": 120, "seed": 7}"#)).unwrap();
    let after = doc(&e);
    let coast = after["coast"].as_array().unwrap();
    assert!(coast.len() > 200, "new points every step: {}", coast.len());
    assert!(maps::errors(&maps::lint(&after), "straight-coast").is_empty(), "{:#?}", maps::errors(&maps::lint(&after), "straight-coast"));
    // The dyke's points and the real one are all still there, as they were, in order.
    let old = before["coast"].as_array().unwrap();
    let dyke: Vec<&Value> = old.iter().filter(|p| p[2] == "dyke").collect();
    let start = coast.iter().position(|p| p == dyke[0]).unwrap();
    assert_eq!(coast[start..start + dyke.len()].iter().collect::<Vec<_>>(), dyke);
    assert!(coast.contains(&old[20]));
    // Cliffs keep a height; nothing new sits more than about three amplitudes off the old line.
    assert!(coast.iter().filter(|p| p[2] == "cliff").all(|p| p[3].as_f64().is_some()));
    let off = |p: &Value| {
        let (x, y) = (p[0].as_f64().unwrap().abs(), p[1].as_f64().unwrap().abs());
        (x.max(y) - 6.0).abs()
    };
    assert!(coast.iter().all(|p| off(p) < 0.75), "{}", coast.iter().map(off).fold(0.0, f64::max));
}

#[test]
fn roughen_coast_is_seeded_and_keeps_the_rest_of_the_ring() {
    let base = square();
    let run = |args: &str| {
        let mut e = open(&base);
        e.apply(&edit("roughen-coast", args)).unwrap();
        doc(&e)["coast"].as_array().unwrap().clone()
    };
    let a = run(r#"{"from": 2, "to": 6, "seed": 3}"#);
    assert_eq!(a, run(r#"{"from": 2, "to": 6, "seed": 3}"#));
    assert_ne!(a, run(r#"{"from": 2, "to": 6, "seed": 4}"#));
    let old = base["coast"].as_array().unwrap();
    assert_eq!(&a[..3], &old[..3]);
    assert_eq!(&a[a.len() - 25..], &old[7..]);
    // A stretch over index 0 keeps point 0's place at the ring's start.
    let wrapped = run(r#"{"from": 30, "to": 2, "seed": 3}"#);
    assert_eq!(&wrapped[wrapped.iter().position(|p| *p == old[2]).unwrap()..wrapped.iter().position(|p| *p == old[30]).unwrap() + 1], &old[2..=30]);
    assert!(wrapped[0].as_array().unwrap()[0].as_f64().unwrap() > -6.2);
}

#[test]
fn roughen_coast_checks_its_arguments() {
    for args in [r#"{"from": 0}"#, r#"{"from": -1, "to": 3}"#, r#"{"from": 0, "to": 3, "amplitude": 0}"#, r#"{"from": 0, "to": 3, "step": 5}"#] {
        assert!(Edit::new("roughen-coast", &Json::parse(args).unwrap()).is_err(), "{args}");
    }
    let err = open(&square()).apply(&edit("roughen-coast", r#"{"from": 0, "to": 99}"#)).unwrap_err();
    assert!(err.contains("0 to 31"), "{err}");
}

/// The square halved down x = 0 into Downs and Highwood, with a ridge across it under a small Tops.
fn ridged() -> Value {
    let mut d = square();
    let region = |name: &str, biome: &str, base: f64, poly: Value| json!({"name": name, "biome": biome, "base": base, "relief": 60, "scale": 1.5, "forest": 0.2, "polygon": poly});
    d["regions"] = json!([
        region("Downs", "meadow", 40.0, json!([[-9, -9], [0, -9], [0, 9], [-9, 9]])),
        region("Highwood", "forest", 40.0, json!([[0, -9], [9, -9], [9, 9], [0, 9]])),
        region("Tops", "alpine", 300.0, json!([[1, 0], [3, -2.5], [5, 0], [3, 2.5]])),
    ]);
    d["ridges"] = json!([{"name": "Spine", "line": [[-3, -3, 380], [0, 0, 520], [3, 3, 420]], "slope": 260}]);
    norm(d)
}

const GROW: &str = r#"{"rules": [{"region": "Tops", "minHeight": 260, "priority": 2}, {"region": "Highwood", "shadow": "lee", "wind": 250},
    {"region": "Downs"}], "margin": 2}"#;

fn inside(poly: &Value, x: f64, y: f64) -> bool {
    let p: Vec<Vec<f64>> = poly.as_array().unwrap().iter().map(|q| vec![q[0].as_f64().unwrap(), q[1].as_f64().unwrap()]).collect();
    island::lookup::contains(&p, x, y)
}

#[test]
fn grow_regions_follows_height_and_rain_shadow() {
    let before = ridged();
    let mut e = open(&before);
    let land = island::ground::land(&e.document, &island::editor::decode(&e.document).unwrap());
    e.apply(&edit("grow-regions", GROW)).unwrap();
    let after = doc(&e);
    let poly = |k: usize| &after["regions"][k]["polygon"];
    // Tops now runs along the ridge's crest, and everything well inside it is high.
    for (x, y) in [(-2.0, -2.0), (0.0, 0.0), (2.0, 2.0)] {
        assert!(inside(poly(2), x, y), "crest at ({x}, {y})");
    }
    for k in 0..200 {
        let (x, y) = (-6.0 + 12.0 * (k % 20) as f64 / 20.0, -6.0 + 12.0 * (k / 20) as f64 / 10.0);
        if inside(poly(2), x, y) && inside(poly(2), x + 0.3, y) && inside(poly(2), x - 0.3, y) {
            assert!(land.height(x * 1000.0, y * 1000.0) > 200.0, "({x}, {y}) is low");
        }
    }
    // The wind comes from the west-south-west: the forest lies in the ridge's lee, the meadow to windward.
    assert!(inside(poly(1), 3.0, -0.5) && !inside(poly(1), -3.0, 1.0));
    assert!(inside(poly(0), -3.0, 1.0));
    // The straight border down x = 0 is gone, and each region kept its other settings.
    let straight = |d: &Value| maps::lint(d).iter().filter(|f| f.check == "straight-edge" && f.error).count();
    assert!(straight(&before) > 0 && straight(&after) == 0, "{} {}", straight(&before), straight(&after));
    assert_eq!(after["regions"][2]["base"], json!(300.0));
    // Same rules, same borders.
    let mut again = open(&before);
    again.apply(&edit("grow-regions", GROW)).unwrap();
    assert_eq!(doc(&again), after);
}

#[test]
fn grow_regions_refuses_what_it_cannot_draw() {
    for args in [r#"{"rules": []}"#, r#"{"rules": [{"region": "Tops", "aspect": "up"}]}"#, r#"{"rules": [{"region": "Tops", "shadow": "west"}]}"#,
        r#"{"rules": [{"region": "Tops", "height": 3}]}"#, r#"{"rules": [{"region": "Tops"}], "cell": 5}"#] {
        assert!(Edit::new("grow-regions", &Json::parse(args).unwrap()).is_err(), "{args}");
    }
    let mut e = open(&ridged());
    let err = e.apply(&edit("grow-regions", r#"{"rules": [{"region": "Nowhere"}]}"#)).unwrap_err();
    assert!(err.contains("no region called Nowhere"), "{err}");
    let err = e.apply(&edit("grow-regions", r#"{"rules": [{"region": "Tops", "minHeight": 5000}]}"#)).unwrap_err();
    assert!(err.contains("fits nowhere"), "{err}");
    e.apply(&edit("set-lock", r#"{"region": "Highwood"}"#)).unwrap();
    let err = e.apply(&edit("grow-regions", GROW)).unwrap_err();
    assert!(err.contains("Highwood"), "{err}");
}

fn on_land(coast: &[Value], x: f64, y: f64) -> bool {
    let ring: Vec<Vec<f64>> = coast.iter().map(|p| vec![p[0].as_f64().unwrap(), p[1].as_f64().unwrap()]).collect();
    island::lookup::contains(&ring, x, y)
}

#[test]
fn ria_bay_drowns_a_valley_into_the_coast() {
    let before = square();
    let mut e = open(&before);
    e.apply(&edit("ria-bay", r#"{"from": 11, "to": 12, "head": [1.2, -0.3], "branches": 3, "seed": 4}"#)).unwrap();
    let after = doc(&e);
    let coast = after["coast"].as_array().unwrap();
    let old = before["coast"].as_array().unwrap();
    // The sea runs up the valley to near its head, the land round it stays.
    for (x, y) in [(5.5, -0.75), (4.0, -0.6), (2.5, -0.45)] {
        assert!(!on_land(coast, x, y), "({x}, {y}) is water");
    }
    assert!(on_land(coast, 0.5, -0.3) && on_land(coast, 4.0, -3.0) && on_land(coast, 4.0, 2.0));
    // Only the points between the mouth's two are new, all cliffs with a height.
    assert_eq!(&coast[..=11], &old[..=11]);
    assert_eq!(&coast[coast.len() - 20..], &old[12..]);
    let new = &coast[12..coast.len() - 20];
    assert!(new.len() > 60 && new.iter().all(|p| p[2] == "cliff" && p[3] == json!(40.0)));
    // It's open to the sea: no lagoon, no ribbon of land left between its arms.
    let found = maps::lint(&after);
    assert!(maps::errors(&found, "lagoon-mouth").is_empty() && maps::errors(&found, "ribbon").is_empty(), "{found:#?}");
}

#[test]
fn ria_bay_refuses_what_would_not_be_a_ria() {
    let mut e = open(&square());
    for (args, says) in [
        (r#"{"from": 11, "to": 12, "head": [9, 0]}"#, "isn't on land"),
        (r#"{"from": 9, "to": 14, "head": [0, 0]}"#, "mouth"),
        (r#"{"from": 11, "to": 12, "head": [5.9, -0.7]}"#, "inland"),
        (r#"{"from": 11, "to": 11, "head": [0, 0]}"#, "two coast points"),
    ] {
        let err = e.apply(&edit("ria-bay", args)).unwrap_err();
        assert!(err.contains(says), "{args}: {err}");
    }
    assert!(Edit::new("ria-bay", &Json::parse(r#"{"from": 1, "to": 2}"#).unwrap()).is_err());
    // A locked point in the mouth stays locked.
    e.apply(&edit("set-lock", r#"{"coast": [12, 12]}"#)).unwrap();
    assert!(e.apply(&edit("ria-bay", r#"{"from": 11, "to": 13, "head": [1.2, -0.3]}"#)).unwrap_err().contains("locked"));
}

/// The biggest step in the seabed between samples 50 m apart past the square's north-east corner, cliffs to the south
/// of it and dunes to the west.
fn seabed_step(d: &Value) -> f64 {
    let e = open(d);
    let land = island::ground::land(&e.document, &island::editor::decode(&e.document).unwrap());
    let h: Vec<f64> = (0..=40).map(|k| k as f64 / 40.0).map(|t| land.height((6.2 + 0.7 * t) * 1000.0, (4.6 + 2.0 * t) * 1000.0)).collect();
    h.windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0, f64::max)
}

#[test]
fn set_seabed_blends_the_coasts_kinds_so_a_headland_leaves_no_wedge() {
    let d = square();
    let nearest = seabed_step(&d);
    let mut e = open(&d);
    e.apply(&edit("set-seabed", r#"{"mode": "blended"}"#)).unwrap();
    assert_eq!(e.document.get("seabed").and_then(|v| v.as_str()), Some("blended"));
    let blended = seabed_step(&doc(&e));
    assert!(nearest > 8.0 && blended < 3.0, "nearest {nearest:.1} m, blended {blended:.1} m");
    e.apply(&edit("set-seabed", r#"{"mode": "nearest"}"#)).unwrap();
    assert!(e.document.get("seabed").is_none());
    assert!(Edit::new("set-seabed", &Json::parse(r#"{"mode": "deep"}"#).unwrap()).is_err());
}
