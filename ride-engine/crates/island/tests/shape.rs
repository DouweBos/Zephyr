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
