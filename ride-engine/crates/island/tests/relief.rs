//! add-range and escarpment (spec/composites/island-editor.md, Map tools): hill country and table edges from ridges
//! and regions, measured on the ground they make.
mod maps;
use island::edit::Edit;
use island::editor::Editor;
use island::json::Json;
use serde_json::Value;

fn edit(command: &str, args: &str) -> Edit {
    Edit::new(command, &Json::parse(args).unwrap()).unwrap()
}

fn open() -> Editor {
    Editor::new(&serde_json::to_string_pretty(&maps::island()).unwrap(), None).unwrap()
}

fn ground(e: &Editor) -> std::sync::Arc<world::AeoliaLand> {
    island::ground::land(&e.document, &island::editor::decode(&e.document).unwrap())
}

/// Rises and falls of over 15 m along a line beside the crest, 100 m at a time.
fn bumps(e: &Editor, from: (f64, f64), to: (f64, f64)) -> usize {
    let land = ground(e);
    let h: Vec<f64> = (0..=80).map(|k| k as f64 / 80.0).map(|t| land.height((from.0 + (to.0 - from.0) * t) * 1000.0, (from.1 + (to.1 - from.1) * t) * 1000.0)).collect();
    let (mut turns, mut rising, mut last) = (0, true, h[0]);
    for &v in &h[1..] {
        if (rising && v < last - 15.0) || (!rising && v > last + 15.0) {
            turns += 1;
            rising = !rising;
        }
        last = if rising { last.max(v) } else { last.min(v) };
    }
    turns
}

const CREST: &str = "[[-4, -1, 450], [0, 0.5, 600], [4, -0.5, 500]]";

#[test]
fn a_range_has_spurs_and_gullies_where_a_ridge_is_a_rod() {
    let mut rod = open();
    rod.apply(&edit("add-ridge", &format!(r#"{{"name": "Spine", "line": {CREST}, "slope": 260}}"#))).unwrap();
    let mut range = open();
    range.apply(&edit("add-range", &format!(r#"{{"name": "Spine", "line": {CREST}, "slope": 260, "seed": 3}}"#))).unwrap();
    let ridges: Vec<Value> = range.document.to_serde()["ridges"].as_array().unwrap().clone();
    // One spur a side per 1.2 km of crest, each with a branch.
    assert_eq!(ridges.len(), 1 + 2 * 2 * 7, "{}", ridges.len());
    assert_eq!(ridges[1]["name"], "Spine spur 1");
    assert_eq!(ridges[2]["name"], "Spine spur 1a");
    for spur in &ridges[1..] {
        let line = spur["line"].as_array().unwrap();
        let (root, tip) = (line[0][2].as_f64().unwrap(), line[line.len() - 1][2].as_f64().unwrap());
        assert!(tip < root, "{} falls away", spur["name"]);
    }
    // The crest wanders and peaks rather than running as drawn.
    let crest = ridges[0]["line"].as_array().unwrap();
    assert!(crest.len() > 10 && crest.iter().any(|p| p[2].as_f64().unwrap() > 610.0));
    // A kilometre off the crest, the rod's flank is smooth and the range's crosses spurs and gullies.
    let (a, b) = ((-3.5, -2.2), (3.5, -1.7));
    let (r, g) = (bumps(&rod, a, b), bumps(&range, a, b));
    assert!(g >= r + 4, "rod {r}, range {g}");
}

#[test]
fn add_range_refuses_clashes_and_bad_arguments() {
    for args in [r#"{"name": "", "line": [[0, 0, 100], [1, 0, 100]]}"#, r#"{"name": "R", "line": [[0, 0, 100]]}"#, r#"{"name": "R", "line": [[0, 0], [1, 0]]}"#,
        r#"{"name": "R", "line": [[0, 0, 100], [1, 0, 100]], "spurs": 99}"#, r#"{"name": "R", "line": [[0, 0, 100], [1, 0, 100]], "slope": 0}"#] {
        assert!(Edit::new("add-range", &Json::parse(args).unwrap()).is_err(), "{args}");
    }
    let mut e = open();
    e.apply(&edit("add-range", &format!(r#"{{"name": "Spine", "line": {CREST}}}"#))).unwrap();
    assert!(e.apply(&edit("add-range", &format!(r#"{{"name": "Spine", "line": {CREST}}}"#))).unwrap_err().contains("already"));
    let err = e.apply(&edit("add-range", r#"{"name": "Far", "line": [[13, 0, 300], [15.5, 0, 300]], "spurLength": 2}"#)).unwrap_err();
    assert!(err.contains("off Aeolia's map"), "{err}");
}

#[test]
fn an_escarpment_raises_a_table_with_a_steep_notched_edge() {
    let mut e = open();
    let before = ground(&e);
    e.apply(&edit("escarpment", r#"{"name": "Tableland", "line": [[-6, -3], [2, -5]], "height": 260, "depth": 3, "seed": 2}"#)).unwrap();
    let doc = e.document.to_serde();
    let table = doc["regions"].as_array().unwrap().iter().find(|r| r["name"] == "Tableland").unwrap().clone();
    assert_eq!((table["base"].as_f64(), table["weight"].as_f64()), (Some(260.0), Some(2.0)));
    assert!(doc["ridges"].as_array().unwrap().iter().any(|r| r["name"] == "Tableland rim"));
    let land = ground(&e);
    let h = |x: f64, y: f64| land.height(x * 1000.0, y * 1000.0);
    // The table lies on the line's left (north here): high a kilometre and a half in, low as far out.
    let (inside, outside) = ((-1.6, -2.6), (-2.4, -5.6));
    assert!(h(inside.0, inside.1) > 170.0 && h(inside.0, inside.1) > before.height(inside.0 * 1000.0, inside.1 * 1000.0) + 100.0, "{}", h(inside.0, inside.1));
    assert!(h(outside.0, outside.1) < 130.0, "{}", h(outside.0, outside.1));
    // Re-entrants cut the edge back: some of the region's outline lies well behind the foot line.
    let poly = table["polygon"].as_array().unwrap();
    let behind = |p: &Value| {
        let (x, y) = (p[0].as_f64().unwrap() + 6.0, p[1].as_f64().unwrap() + 3.0);
        (-x * -2.0 + y * 8.0) / 8.0f64.hypot(2.0)
    };
    assert!(poly.iter().take(80).filter(|p| behind(p) > 0.4).count() > 3);
    assert!(Edit::new("escarpment", &Json::parse(r#"{"name": "T", "line": [[0, 0], [1, 0]], "height": 5}"#).unwrap()).is_err());
}
