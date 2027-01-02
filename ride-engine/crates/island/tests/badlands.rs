//! badlands (spec/composites/island-editor.md, Map tools): a plateau's edge broken into spurs, canyons and buttes,
//! its top given washes, dunes and a tilt, measured on the outline and the ground they make.
use island::edit::Edit;
use island::editor::Editor;
use island::json::Json;
use serde_json::{json, Value};

mod maps;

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
    // The edge is the region's own and sharp all round (the track stays on the top); no ridge is laid along it.
    let edge = &doc["regions"][0]["edge"];
    assert!(edge["cliff"].as_f64().unwrap() >= 60.0 && edge["talus"].as_f64().unwrap() > edge["cliff"].as_f64().unwrap());
    assert!(edge.get("lines").is_none());
    assert!(doc["ridges"].as_array().unwrap().is_empty());
    // Buttes stand off the edge on open ground, each a small sharp-edged table of the plateau's country.
    let all = names(&doc, "regions", "badlands butte");
    let (caps, buttes): (Vec<&Value>, Vec<&Value>) = all.iter().partition(|b| b["name"].as_str().unwrap().ends_with(" cap"));
    assert!(buttes.len() >= 2);
    for b in &all {
        let outline = ring(&b["polygon"]);
        assert!(outline.iter().all(|p| !inside(&new, *p) && to_ring(&new, *p) > 0.3), "{}", b["name"]);
        assert_eq!(b["biome"], "dunes");
        assert!(b["edge"].get("lines").is_none());
    }
    assert!(buttes.iter().all(|b| b["edge"]["cliff"].as_f64().unwrap() >= 50.0));
    // No stamped pucks: most are elongated or lobed, their sizes vary, and a few keep a caprock step on top.
    let stretch = |b: &Value| {
        let o = ring(&b["polygon"]);
        let n = o.len() as f64;
        let c = (o.iter().map(|p| p.0).sum::<f64>() / n, o.iter().map(|p| p.1).sum::<f64>() / n);
        let d: Vec<f64> = o.iter().map(|p| (p.0 - c.0).hypot(p.1 - c.1)).collect();
        (d.iter().copied().fold(0.0, f64::max) / d.iter().copied().fold(f64::MAX, f64::min), d.iter().copied().fold(0.0, f64::max))
    };
    let shapes: Vec<(f64, f64)> = buttes.iter().map(|b| stretch(b)).collect();
    assert!(shapes.iter().filter(|s| s.0 > 1.5).count() * 2 >= shapes.len(), "{shapes:?}");
    let sizes: Vec<f64> = shapes.iter().map(|s| s.1).collect();
    assert!(sizes.iter().copied().fold(0.0, f64::max) > 1.8 * sizes.iter().copied().fold(f64::MAX, f64::min), "{sizes:?}");
    assert!(!caps.is_empty());
    for cap in &caps {
        let name = cap["name"].as_str().unwrap().trim_end_matches(" cap");
        let under = buttes.iter().find(|b| b["name"] == name).unwrap();
        assert!(ring(&cap["polygon"]).iter().all(|p| inside(&ring(&under["polygon"]), *p)));
        assert!(cap["base"].as_f64().unwrap() - under["base"].as_f64().unwrap() >= 25.0);
    }
    // The top: a tilt, dunes and washes, at least one a canyon's.
    let surface = &doc["regions"][0]["surface"];
    let num = |v: &Value| v.as_f64().unwrap();
    assert_eq!((num(&surface["tilt"][0]), num(&surface["tilt"][1]), num(&surface["dunes"][0])), (0.0, 10.0, 6.0));
    // Washes make a network: more than one per canyon, some joining others, deep enough to show.
    let washes = surface["washes"].as_array().unwrap();
    assert!(washes.len() >= 8 && washes.iter().filter(|w| w["line"][0][2].as_f64().unwrap() < 200.0).all(|w| w["line"].as_array().unwrap().iter().any(|q| q[2].as_f64().unwrap() >= 12.0)));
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
    // Canyons cut back several hundred metres deep, the top standing straight over the floor.
    let rim = ring(&doc["regions"][0]["polygon"]);
    let mid = line[line.len() / 2];
    let beside = rim.iter().map(|p| (p.0 - mid.0).hypot(p.1 - mid.1)).fold(f64::MAX, f64::min);
    let top = (0..16).map(|k| { let a = k as f64 * std::f64::consts::TAU / 16.0; (mid.0 + (beside + 0.35) * a.cos(), mid.1 + (beside + 0.35) * a.sin()) }).filter(|p| inside(&rim, *p)).map(h).fold(f64::MIN, f64::max);
    assert!(top - floor > 250.0, "canyon {floor:.0} m under a top of {top:.0} m");
    // Each butte is a solid table: flat over its whole top (its caprock, where it keeps one, flat at its own level),
    // no hollow in the middle, and a skirt falling away round it.
    let all = names(&doc, "regions", "badlands butte");
    for b in all.iter().filter(|b| !b["name"].as_str().unwrap().ends_with(" cap")) {
        let outline = ring(&b["polygon"]);
        let n = outline.len() as f64;
        let c = (outline.iter().map(|p| p.0).sum::<f64>() / n, outline.iter().map(|p| p.1).sum::<f64>() / n);
        let cap = all.iter().find(|k| k["name"].as_str().unwrap() == format!("{} cap", b["name"].as_str().unwrap())).map(|k| (ring(&k["polygon"]), k["base"].as_f64().unwrap()));
        let level = b["base"].as_f64().unwrap();
        let tops: Vec<(f64, f64)> = outline
            .iter()
            .step_by(4)
            .flat_map(|p| [0.0, 0.4, 0.8].map(|t| (c.0 + (p.0 - c.0) * t, c.1 + (p.1 - c.1) * t)))
            .filter(|q| cap.as_ref().is_none_or(|(o, _)| to_ring(o, *q) > 0.15))
            .map(|q| (h(q), cap.as_ref().filter(|(o, _)| inside(o, q)).map_or(level, |(_, l)| *l)))
            .collect();
        assert!(tops.iter().all(|(t, l)| (t - l).abs() < 25.0), "{}: top {tops:?} at {level}", b["name"]);
        // Straight out from the outline, square to it, so an elongated or notched one is measured fairly.
        let m = outline.len();
        let out = |k: f64| {
            (0..m)
                .step_by(4)
                .map(|i| {
                    let (a, b, p) = (outline[(i + m - 1) % m], outline[(i + 1) % m], outline[i]);
                    let (nx, ny) = (b.1 - a.1, a.0 - b.0);
                    let l = nx.hypot(ny);
                    let sign = if nx * (p.0 - c.0) + ny * (p.1 - c.1) >= 0.0 { 1.0 } else { -1.0 };
                    (p.0 + sign * nx / l * k, p.1 + sign * ny / l * k)
                })
                // A ray across a notch lands on the butte again: it's left out.
                .filter(|q| !inside(&outline, *q) && to_ring(&outline, *q) > k * 0.6)
                .map(h)
                .collect::<Vec<f64>>()
        };
        let (near, far) = (out(0.15), out(0.6));
        let low = |v: &[f64]| v.iter().copied().fold(f64::MAX, f64::min);
        assert!(near.iter().all(|h| level - h > 80.0) && low(&near) > low(&far), "{}: {level} then {near:?}, {far:?}", b["name"]);
    }
    // Nor a bank at the foot: out from the rim the ground only falls, over cliff and talus to the plain.
    let others: Vec<Vec<(f64, f64)>> = std::iter::once(rim.clone()).chain(names(&doc, "regions", "badlands butte").iter().map(|b| ring(&b["polygon"]))).collect();
    let n = rim.len();
    for i in (0..n).step_by(2) {
        let (a, b) = (rim[(i + n - 1) % n], rim[(i + 1) % n]);
        let l = (b.0 - a.0).hypot(b.1 - a.1);
        let out = ((b.1 - a.1) / l, -(b.0 - a.0) / l);
        let ray: Vec<(f64, f64)> = (1..=28).map(|k| k as f64 * 0.025).map(|s| (rim[i].0 + out.0 * s, rim[i].1 + out.1 * s)).collect();
        // Only rays out onto open plain: none heading for another stretch of the rim (across a canyon) or a butte.
        let open = ray.iter().enumerate().all(|(k, p)| !inside(&rim, *p) && to_ring(&rim, *p) > 0.025 * (k + 1) as f64 * 0.7 - 0.02 && others[1..].iter().all(|o| to_ring(o, *p) > 0.9));
        if !open {
            continue;
        }
        let hs: Vec<f64> = ray.iter().map(|p| h(*p)).collect();
        let rise = hs.iter().scan(f64::MAX, |low, v| { *low = low.min(*v); Some(v - *low) }).fold(0.0, f64::max);
        assert!(rise < 8.0, "a {rise:.0} m bank out from the rim at {:?}: {:?}", rim[i], hs.iter().map(|v| v.round()).collect::<Vec<_>>());
    }
    // No wall on the rim with a trough behind it, anywhere round the plateau.
    // Washes are channels cut on purpose, kept off the rim but where they pour over, so rays across them are left out.
    let channels: Vec<(Vec<(f64, f64)>, f64)> = doc["regions"][0]["surface"]["washes"].as_array().unwrap().iter().map(|w| (ring(&w["line"]), w["width"].as_f64().unwrap() * 1.3)).collect();
    // The cliff isn't one profile all round: in places a sheer caprock over its talus, in others stepped ledges.
    let (ledged, caprock, seen) = maps::cliff_styles(&land, &rim, 2, |_| true);
    assert!(seen >= 20 && ledged * 7 >= seen && caprock * 7 >= seen, "{ledged} ledged and {caprock} caprock of {seen}");
    let (dip, at) = maps::lip_off(&land, &rim, 2, &channels);
    assert!(dip < 12.0, "a {dip:.0} m trough behind the rim at {at:?}");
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
    // No butte comes near it.
    let road = [(-4.0, 0.5), (-2.0, 1.0), (0.0, 0.2), (2.0, -0.6), (4.0, -0.5)];
    for b in names(&doc, "regions", "badlands butte") {
        assert!(ring(&b["polygon"]).iter().all(|q| to_ring(&road, *q) > 0.3), "{}", b["name"]);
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

#[test]
fn badlands_clear_and_run_again_without_hand_editing() {
    let first = open(&mesa()).document.to_serde()["regions"][0].clone();
    // Cleared, the plateau is as it was: its outline back, no surface, edge or buttes.
    let mut e = broken();
    e.apply(&edit("clear-badlands", r#"{"region": "Red Mesa"}"#)).unwrap();
    let doc = e.document.to_serde();
    assert_eq!(doc["regions"].as_array().unwrap().len(), 1);
    assert_eq!(doc["regions"][0], first);
    assert!(e.apply(&edit("clear-badlands", r#"{"region": "Red Mesa"}"#)).unwrap_err().contains("isn't badlands"));
    // replace=true runs it again as if on the plateau as it was: another seed gives what it gives on a fresh one.
    let mut again = broken();
    again.apply(&edit("badlands", r#"{"region": "Red Mesa", "seed": 5, "replace": true}"#)).unwrap();
    let mut fresh = open(&mesa());
    fresh.apply(&edit("badlands", r#"{"region": "Red Mesa", "seed": 5}"#)).unwrap();
    assert_eq!(again.document.to_serde(), fresh.document.to_serde());
    // An edge the region had before (escarpment's) comes back.
    let mut sharp = mesa();
    sharp["regions"][0]["edge"] = json!({"cliff": 90, "talus": 200});
    let mut e = open(&sharp);
    e.apply(&edit("badlands", BADLANDS)).unwrap();
    e.apply(&edit("clear-badlands", r#"{"region": "Red Mesa"}"#)).unwrap();
    assert_eq!(e.document.to_serde()["regions"][0], open(&sharp).document.to_serde()["regions"][0]);
}
