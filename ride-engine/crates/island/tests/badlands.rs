//! badlands (spec/composites/island-editor.md, Map tools): a plateau's edge broken into spurs, canyons and buttes,
//! its top given washes, dunes and a tilt, measured on the outline and the ground they make.
use island::edit::Edit;
use island::editor::Editor;
use island::json::Json;
use serde_json::{json, Value};

fn edit(command: &str, args: &str) -> Edit {
    Edit::new(command, &Json::parse(args).unwrap()).unwrap()
}

/// A 30 km island of heath at 60 m with a lobed plateau 14 by 9 km at 500 m and a track across its top.
fn mesa() -> Value {
    let mut coast = Vec::new();
    for (a, b) in [((-15.0, -15.0), (15.0, -15.0)), ((15.0, -15.0), (15.0, 15.0)), ((15.0, 15.0), (-15.0, 15.0)), ((-15.0, 15.0), (-15.0, -15.0))] {
        for k in 0..10 {
            let t = k as f64 / 10.0;
            coast.push(json!([a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, "beach"]));
        }
    }
    let polygon: Vec<Value> = (0..48)
        .map(|k| {
            let a = k as f64 / 48.0 * std::f64::consts::TAU;
            let r = 1.0 + 0.08 * (3.0 * a).sin() + 0.05 * (5.0 * a).cos();
            json!([(7.0 * r * a.cos() * 1000.0).round() / 1000.0, (4.5 * r * a.sin() * 1000.0).round() / 1000.0])
        })
        .collect();
    json!({
        "extent": [-18, -18, 18, 18], "coast": coast,
        "default": {"biome": "heath", "base": 60, "relief": 30, "scale": 1.2, "forest": 0.05},
        "regions": [{"name": "Red Mesa", "biome": "dunes", "base": 500, "relief": 40, "scale": 2.0, "forest": 0.0, "weight": 2, "polygon": polygon}],
        "ridges": [], "rivers": [], "lakes": [], "clearings": [], "flats": [],
        "junctions": [{"id": "w", "name": "West Well", "x": -4.0, "y": 0.5}, {"id": "e", "name": "East Well", "x": 4.0, "y": -0.5}],
        "roads": [{"name": "Mesa Track", "from": "w", "to": "e", "class": "country", "path": [[-2, 1.0], [0, 0.2], [2, -0.6]]}],
        "towns": [], "centres": [], "streets": [], "landmarks": [], "islets": [], "bridges": []
    })
}

fn open(d: &Value) -> Editor {
    Editor::new(&serde_json::to_string_pretty(d).unwrap(), None).unwrap()
}

const BADLANDS: &str = r#"{"region": "Red Mesa", "seed": 2, "tilt": 10, "tiltToward": 0}"#;

fn broken() -> Editor {
    let mut e = open(&mesa());
    e.apply(&edit("badlands", BADLANDS)).unwrap();
    e
}

fn ring(v: &Value) -> Vec<(f64, f64)> {
    v.as_array().unwrap().iter().map(|p| (p[0].as_f64().unwrap(), p[1].as_f64().unwrap())).collect()
}

fn inside(ring: &[(f64, f64)], p: (f64, f64)) -> bool {
    island::lookup::contains(&ring.iter().map(|q| vec![q.0, q.1]).collect::<Vec<_>>(), p.0, p.1)
}

fn to_ring(ring: &[(f64, f64)], p: (f64, f64)) -> f64 {
    (0..ring.len())
        .map(|i| {
            let (a, b) = (ring[i], ring[(i + 1) % ring.len()]);
            let (dx, dy) = (b.0 - a.0, b.1 - a.1);
            let t = (((p.0 - a.0) * dx + (p.1 - a.1) * dy) / (dx * dx + dy * dy).max(1e-12)).clamp(0.0, 1.0);
            (p.0 - a.0 - dx * t).hypot(p.1 - a.1 - dy * t)
        })
        .fold(f64::MAX, f64::min)
}

fn perimeter(ring: &[(f64, f64)]) -> f64 {
    (0..ring.len()).map(|i| (ring[(i + 1) % ring.len()].0 - ring[i].0).hypot(ring[(i + 1) % ring.len()].1 - ring[i].1)).sum()
}

fn names<'a>(doc: &'a Value, key: &str, part: &str) -> Vec<&'a Value> {
    doc[key].as_array().unwrap().iter().filter(|r| r["name"].as_str().unwrap().contains(part)).collect()
}

#[test]
fn badlands_break_a_plateau_edge_into_spurs_canyons_and_buttes() {
    let before = mesa();
    let old = ring(&before["regions"][0]["polygon"]);
    let e = broken();
    let doc = e.document.to_serde();
    let new = ring(&doc["regions"][0]["polygon"]);
    assert!(perimeter(&new) > perimeter(&old) * 1.3, "{:.1} km from {:.1}", perimeter(&new), perimeter(&old));
    // Spurs stand out past the old edge; canyons cut back over a kilometre into the table.
    assert!(new.iter().any(|p| !inside(&old, *p) && to_ring(&old, *p) > 0.4));
    assert!(new.iter().any(|p| inside(&old, *p) && to_ring(&old, *p) > 1.0));
    // A rim that isn't one terrace: pieces of differing steepness, with gaps where the edge is plain slope.
    let rims = names(&doc, "ridges", "badlands rim");
    let mut slopes: Vec<i64> = rims.iter().map(|r| r["slope"].as_f64().unwrap() as i64).collect();
    slopes.sort();
    slopes.dedup();
    assert!(rims.len() >= 6 && slopes.len() >= 4, "{} rims, slopes {slopes:?}", rims.len());
    assert!(!names(&doc, "ridges", "badlands apron").is_empty());
    // Buttes stand off the edge, each on open ground, with a talus cone.
    let buttes = names(&doc, "flats", "badlands butte");
    assert!(buttes.len() >= 2 && names(&doc, "ridges", "talus").len() >= 2);
    for b in &buttes {
        let p = (b["x"].as_f64().unwrap(), b["y"].as_f64().unwrap());
        assert!(!inside(&new, p) && to_ring(&new, p) > b["inner"].as_f64().unwrap(), "{b}");
    }
    // The top: a tilt, dunes and washes, at least one a canyon's.
    let surface = &doc["regions"][0]["surface"];
    let num = |v: &Value| v.as_f64().unwrap();
    assert_eq!((num(&surface["tilt"][0]), num(&surface["tilt"][1]), num(&surface["dunes"][0])), (0.0, 10.0, 5.0));
    assert!(surface["washes"].as_array().unwrap().iter().any(|w| w["line"][0][2].as_f64().unwrap() > 200.0));
    // Seeded: the same seed makes the same country, another a different one.
    assert_eq!(broken().document.to_serde(), doc);
    let mut other = open(&mesa());
    other.apply(&edit("badlands", r#"{"region": "Red Mesa", "seed": 3, "tilt": 10, "tiltToward": 0}"#)).unwrap();
    assert_ne!(other.document.to_serde()["regions"][0]["polygon"], doc["regions"][0]["polygon"]);
}

#[test]
fn badlands_carve_canyons_raise_buttes_and_tilt_the_top_but_keep_the_road_graded() {
    let before = open(&mesa());
    let e = broken();
    let doc = e.document.to_serde();
    let land = island::ground::land(&e.document, &island::editor::decode(&e.document).unwrap());
    let h = |p: (f64, f64)| land.height(p.0 * 1000.0, p.1 * 1000.0);
    // A canyon's floor lies well below the table beside it.
    let canyon = doc["regions"][0]["surface"]["washes"].as_array().unwrap().iter().find(|w| w["line"][0][2].as_f64().unwrap() > 200.0).unwrap();
    let line = ring(&canyon["line"]);
    let floor = h(line[line.len() / 2]);
    assert!(floor < 330.0, "canyon floor {floor:.0} m");
    // A butte's top stands near the table's height, far over the ground round it.
    let b = names(&doc, "flats", "badlands butte")[0];
    let p = (b["x"].as_f64().unwrap(), b["y"].as_f64().unwrap());
    let (crown, below) = (h(p), h((p.0 + b["inner"].as_f64().unwrap() + 1.2, p.1)).min(h((p.0 - b["inner"].as_f64().unwrap() - 1.2, p.1))));
    assert!(crown > 440.0 && crown - below > 250.0, "butte {crown:.0} m over {below:.0} m");
    // Tilted north-down 10 m a km: four km apart across the middle, the north end stands lower, about 40 m.
    let mean = |y: f64| (-10..=10).map(|k| h((k as f64 * 0.15, y))).sum::<f64>() / 21.0;
    let fall = mean(-2.0) - mean(2.0);
    assert!((20.0..=60.0).contains(&fall), "falls {fall:.0} m to the north");
    // The track across the top keeps its grade.
    let steepest = |e: &Editor| {
        let p = island::preview::make(&e.document).unwrap();
        let s = &p.road("Mesa Track").unwrap().samples;
        s.windows(2).map(|w| (w[1].elevation_m - w[0].elevation_m).abs() / (w[1].x - w[0].x).hypot(w[1].y - w[0].y).max(1.0)).fold(0.0, f64::max)
    };
    let (was, now) = (steepest(&before), steepest(&e));
    assert!(now < 0.06 && now < was + 0.03, "Mesa Track {was:.3} → {now:.3}");
    // No rim, apron or butte comes near it.
    let road = [(-4.0, 0.5), (-2.0, 1.0), (0.0, 0.2), (2.0, -0.6), (4.0, -0.5)];
    for r in names(&doc, "ridges", "badlands") {
        for q in r["line"].as_array().unwrap() {
            let q = (q[0].as_f64().unwrap(), q[1].as_f64().unwrap());
            assert!(to_ring(&road, q) > 0.3, "{} at {q:?}", r["name"]);
        }
    }
}

#[test]
fn badlands_refuse_what_they_cannot_make() {
    let mut e = open(&mesa());
    assert!(e.apply(&edit("badlands", r#"{"region": "Nowhere"}"#)).unwrap_err().contains("no region"));
    for bad in [r#"{"region": "Red Mesa", "canyons": 40}"#, r#"{"region": "Red Mesa", "tilt": 80}"#, r#"{"region": "Red Mesa", "edge": [[1, 1]]}"#] {
        assert!(Edit::new("badlands", &Json::parse(bad).unwrap()).is_err(), "{bad}");
    }
    e.apply(&edit("badlands", BADLANDS)).unwrap();
    assert!(e.apply(&edit("badlands", BADLANDS)).unwrap_err().contains("already"));
    // Only the stretch of outline named is broken; the rest stays as it was.
    let mut part = open(&mesa());
    part.apply(&edit("badlands", r#"{"region": "Red Mesa", "edge": [[7.0, -1.5], [7.5, 0], [7.0, 2.0]], "canyons": 1, "spurs": 1, "seed": 4}"#)).unwrap();
    let old = ring(&mesa()["regions"][0]["polygon"]);
    let new = ring(&part.document.to_serde()["regions"][0]["polygon"]);
    let west: Vec<_> = old.iter().filter(|p| p.0 < 0.0).collect();
    assert!(west.iter().all(|p| new.contains(p)));
}
