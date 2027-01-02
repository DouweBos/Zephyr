//! fjord (spec/composites/island-editor.md, Map tools): a long steep-walled inlet with a sill, a deepening basin and a
//! shallow head, measured on the coast and the ground it makes.
mod maps;
use island::edit::Edit;
use island::editor::Editor;
use island::json::Json;
use serde_json::{json, Value};

fn edit(command: &str, args: &str) -> Edit {
    Edit::new(command, &Json::parse(args).unwrap()).unwrap()
}

/// A 24 km square cliffed all round, points every 1.5 km; the east side's run from index 16 at (12, -12).
fn square() -> Value {
    let mut pts = Vec::new();
    for (a, b) in [((-12.0, -12.0), (12.0, -12.0)), ((12.0, -12.0), (12.0, 12.0)), ((12.0, 12.0), (-12.0, 12.0)), ((-12.0, 12.0), (-12.0, -12.0))] {
        for k in 0..16 {
            let t = k as f64 / 16.0;
            pts.push(json!([a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, "cliff", 40]));
        }
    }
    maps::design(pts, vec![])
}

const FJORD: &str = r#"{"name": "Longfjord", "from": 23, "to": 24, "path": [[9, -0.5], [6, 0.5], [3, -0.5], [1, -2]], "width": 1.2, "seed": 3}"#;

fn carved() -> Editor {
    let mut e = Editor::new(&serde_json::to_string_pretty(&square()).unwrap(), None).unwrap();
    e.apply(&edit("fjord", FJORD)).unwrap();
    e
}

fn land(e: &Editor) -> std::sync::Arc<world::AeoliaLand> {
    island::ground::land(&e.document, &island::editor::decode(&e.document).unwrap())
}

fn points(v: &Value) -> Vec<(f64, f64)> {
    v.as_array().unwrap().iter().map(|p| (p[0].as_f64().unwrap(), p[1].as_f64().unwrap())).collect()
}

fn to_segment(p: (f64, f64), a: (f64, f64), b: (f64, f64)) -> f64 {
    let (dx, dy) = (b.0 - a.0, b.1 - a.1);
    let t = (((p.0 - a.0) * dx + (p.1 - a.1) * dy) / (dx * dx + dy * dy).max(1e-12)).clamp(0.0, 1.0);
    (p.0 - a.0 - dx * t).hypot(p.1 - a.1 - dy * t)
}

fn to_coast(coast: &[(f64, f64)], p: (f64, f64)) -> f64 {
    (0..coast.len()).map(|i| to_segment(p, coast[i], coast[(i + 1) % coast.len()])).fold(f64::MAX, f64::min)
}

#[test]
fn a_fjord_is_long_narrow_and_open_with_no_spikes() {
    let e = carved();
    let doc = e.document.to_serde();
    let coast = points(&doc["coast"]);
    let basin = &doc["basins"][0];
    assert_eq!(basin["name"], "Longfjord");
    let centre = points(&basin["line"]);
    let length: f64 = centre.windows(2).map(|w| (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1)).sum();
    assert!((5.0..=20.0).contains(&length), "{length:.1} km");
    let island = |x: f64, y: f64| island::lookup::contains(&coast.iter().map(|p| vec![p.0, p.1]).collect::<Vec<_>>(), x, y);
    // Water all along its centre; the land far off stays.
    assert!(centre.iter().all(|p| !island(p.0, p.1)));
    assert!(island(0.0, 8.0) && island(0.0, -8.0) && island(-8.0, 0.0));
    // About as wide as asked all the way, never pinched to a slit nor bulging into a bay (its last half km is the head).
    for p in &centre[1..centre.len() - 2] {
        let half = to_coast(&coast, *p);
        assert!((0.3..=0.8).contains(&half), "half width {half:.2} km at {p:?}");
    }
    // No spikes: the new shore never doubles back on itself at a point.
    let new = &coast[24..coast.len() - 8];
    for w in new.windows(3) {
        let (a, b) = ((w[1].0 - w[0].0, w[1].1 - w[0].1), (w[2].0 - w[1].0, w[2].1 - w[1].1));
        let turn = ((a.0 * b.0 + a.1 * b.1) / (a.0.hypot(a.1) * b.0.hypot(b.1)).max(1e-12)).clamp(-1.0, 1.0).acos().to_degrees();
        assert!(turn < 135.0, "a {turn:.0}° turn at {:?}", w[1]);
    }
    // Two arms, each with its own basin, and walls with hanging valleys.
    let names: Vec<&str> = doc["basins"].as_array().unwrap().iter().map(|b| b["name"].as_str().unwrap()).collect();
    assert_eq!(names, ["Longfjord", "Longfjord arm 1", "Longfjord arm 2"]);
    let ridges: Vec<&str> = doc["ridges"].as_array().unwrap().iter().map(|r| r["name"].as_str().unwrap()).collect();
    assert!(ridges.contains(&"Longfjord wall head") && ridges.contains(&"Longfjord fjell head") && ridges.iter().filter(|r| r.contains("hanging")).count() == 4, "{ridges:?}");
    let found = maps::lint(&doc);
    assert!(maps::errors(&found, "lagoon-mouth").is_empty() && maps::errors(&found, "ribbon").is_empty(), "{found:#?}");
}

#[test]
fn a_fjords_floor_has_a_sill_deepens_inland_and_shallows_at_its_head() {
    let e = carved();
    let doc = e.document.to_serde();
    let centre = points(&doc["basins"][0]["line"]);
    let ground = land(&e);
    let h = |p: (f64, f64)| ground.height(p.0 * 1000.0, p.1 * 1000.0);
    let n = centre.len();
    let (sill, inner, head) = (h(centre[0]), h(centre[n * 2 / 5]), h(centre[n - 1]));
    assert!(sill > -40.0 && inner < -100.0 && head > -20.0 && head < 0.0, "sill {sill:.0}, basin {inner:.0}, head {head:.0} m");
    // A U across it: a flat floor with steep walls standing high over the water.
    let (a, b) = (centre[n * 2 / 5], centre[n * 2 / 5 + 1]);
    let across = {
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        let l = dx.hypot(dy);
        (-dy / l, dx / l)
    };
    let off = |k: f64| h((a.0 + across.0 * k, a.1 + across.1 * k));
    assert!((off(0.15) - inner).abs() < inner.abs() * 0.15 && (off(-0.15) - inner).abs() < inner.abs() * 0.15, "floor {:.0} {inner:.0} {:.0}", off(-0.15), off(0.15));
    let walls = [1.0, -1.0].map(|s| (1..=12).map(|k| off(s * (0.5 + k as f64 * 0.05))).fold(f64::MIN, f64::max));
    assert!(walls.iter().all(|&w| w > 350.0), "walls {walls:?}");
    // Without its basin the floor is the plain shelf, so the depth is the basin's.
    let mut plain = doc.clone();
    plain.as_object_mut().unwrap().remove("basins");
    let flat = Editor::new(&serde_json::to_string_pretty(&plain).unwrap(), None).unwrap();
    let shelf = land(&flat).height(centre[n * 2 / 5].0 * 1000.0, centre[n * 2 / 5].1 * 1000.0);
    assert!(shelf > -31.0, "shelf {shelf:.0} m");
}

#[test]
fn fjord_refuses_what_would_not_be_a_fjord() {
    let mut e = Editor::new(&serde_json::to_string_pretty(&square()).unwrap(), None).unwrap();
    for (args, says) in [
        (r#"{"name": "F", "from": 23, "to": 24, "path": [[9, -0.5]]}"#, "5 to 20"),
        (r#"{"name": "F", "from": 23, "to": 24, "path": [[9, -0.5], [-14, 0]]}"#, "isn't on land"),
        (r#"{"name": "F", "from": 20, "to": 26, "path": [[5, 0]]}"#, "mouth"),
        (r#"{"name": "F", "from": 23, "to": 24, "path": [[9, 0.5], [9.5, -1.5], [2, 0]]}"#, "cross"),
    ] {
        let err = e.apply(&edit("fjord", args)).unwrap_err();
        assert!(err.contains(says), "{args}: {err}");
    }
    for bad in [r#"{"name": "F", "from": 23, "to": 24, "path": [[5, 0]], "width": 3}"#, r#"{"name": "F", "from": 23, "to": 24, "path": [[5, 0]], "sill": 100, "depth": 80}"#] {
        assert!(Edit::new("fjord", &Json::parse(bad).unwrap()).is_err(), "{bad}");
    }
    e.apply(&edit("fjord", FJORD)).unwrap();
    assert!(e.apply(&edit("fjord", r#"{"name": "Longfjord", "from": 40, "to": 41, "path": [[-6, 9]]}"#)).unwrap_err().contains("already"));
}
