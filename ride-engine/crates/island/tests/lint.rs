//! `lint`: docs/MAP-DESIGN.md's checklist as code (spec/composites/island-editor.md, Map checks), each check proved
//! on a test island that breaks it and one that doesn't.
mod maps;
use maps::*;
use serde_json::{json, Value};
use std::f64::consts::{PI, TAU};

#[test]
fn a_natural_island_passes() {
    let found = lint(&island());
    let errors: Vec<_> = found.iter().filter(|f| f.error).collect();
    assert!(errors.is_empty(), "{errors:#?}");
    // Naming no climates is said, not failed.
    assert!(found.iter().any(|f| f.check == "climate-buffer" && !f.error));
}

#[test]
fn straight_coasts_are_found_unless_dyke_or_real() {
    let square = |kind: &str, extra: Option<Value>| {
        let mut pts = Vec::new();
        for (a, b) in [((-6.0, -6.0), (6.0, -6.0)), ((6.0, -6.0), (6.0, 6.0)), ((6.0, 6.0), (-6.0, 6.0)), ((-6.0, 6.0), (-6.0, -6.0))] {
            for k in 0..12 {
                let t = k as f64 / 12.0;
                let mut p = json!([a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, kind]);
                if let Some(e) = &extra {
                    p.as_array_mut().unwrap().push(e.clone());
                }
                pts.push(p);
            }
        }
        design(pts, wedges())
    };
    let found = lint(&square("beach", None));
    let runs = errors(&found, "straight-coast");
    assert_eq!(runs.len(), 4, "{runs:#?}");
    assert!(runs[0].message.contains("12.0 km") && runs[0].fix.contains("roughen-coast"));
    assert!(errors(&lint(&square("dyke", None)), "straight-coast").is_empty());
    assert!(errors(&lint(&square("beach", Some(json!({"real": "Polder"})))), "straight-coast").is_empty());
}

/// A 12 km square whose sides bow out as arcs of `radius` km (none for ruler-straight), a point every 250 m.
fn bowed(kind: &str, radius: Option<f64>) -> Value {
    bowed_every(kind, radius, 48)
}

fn bowed_every(kind: &str, radius: Option<f64>, per_side: usize) -> Value {
    let mut pts = Vec::new();
    for (a, b) in [((-6.0, -6.0), (6.0, -6.0)), ((6.0, -6.0), (6.0, 6.0)), ((6.0, 6.0), (-6.0, 6.0)), ((-6.0, 6.0), (-6.0, -6.0))] {
        let (nx, ny) = ((b.1 - a.1) / 12.0, -(b.0 - a.0) / 12.0);
        for k in 0..per_side {
            let t = k as f64 / per_side as f64;
            let u = (t - 0.5) * 12.0;
            let bow = radius.map_or(0.0, |r: f64| (r * r - u * u).sqrt() - (r * r - 36.0).sqrt());
            pts.push(json!([round(a.0 + (b.0 - a.0) * t + nx * bow), round(a.1 + (b.1 - a.1) * t + ny * bow), kind]));
        }
    }
    design(pts, wedges())
}

#[test]
fn sandy_coasts_may_run_long_in_a_gentle_arc() {
    // Arcs 40 km across pass on dunes and beaches; the same arc of cliffs, or ruler-straight dunes, doesn't.
    for kind in ["dune", "beach"] {
        let found = lint(&bowed(kind, Some(40.0)));
        assert!(found.iter().all(|f| f.check != "straight-coast"), "{kind}: {:#?}", errors(&found, "straight-coast"));
    }
    assert!(!errors(&lint(&bowed("cliff", Some(40.0))), "straight-coast").is_empty());
    let ruler = lint(&bowed("dune", None));
    assert_eq!(errors(&ruler, "straight-coast").len(), 4);
    assert!(errors(&ruler, "straight-coast")[0].fix.contains("character=sandy"));
    // Points 3 km apart on the same arc are ruled lines meeting at bends, not an arc.
    assert!(!errors(&lint(&bowed_every("dune", Some(40.0), 4)), "straight-coast").is_empty());
    // Bowed less than a 60 km circle would bow it, a long run is flat enough to read as ruled.
    assert!(!errors(&lint(&bowed("dune", Some(150.0))), "straight-coast").is_empty());
}

#[test]
fn a_locked_islets_ribbon_is_allowed() {
    // A sliver islet 3 km long and 300 m wide is a ribbon, unless it's a real one, locked.
    let islet = |flags: Option<Value>| {
        let mut ring = vec![json!([-1.5, 11.0, "beach"]), json!([1.5, 11.0, "beach"]), json!([1.5, 11.3, "beach"]), json!([-1.5, 11.3, "beach"])];
        if let Some(f) = flags {
            for p in &mut ring {
                p.as_array_mut().unwrap().push(f.clone());
            }
        }
        let mut d = island();
        d["islets"] = json!([{"name": "Platia", "coast": ring}]);
        d
    };
    assert_eq!(errors(&lint(&islet(None)), "ribbon").len(), 1);
    assert!(errors(&lint(&islet(Some(json!({"real": "Argolic Gulf"})))), "ribbon").is_empty());
    assert!(errors(&lint(&islet(Some(json!({"locked": true})))), "ribbon").is_empty());
}

#[test]
fn dry_country_may_meet_ice_in_a_ranges_rain_shadow() {
    // Alpine country west of a north-south range, canyon country east of it: the wind (from 250°) crosses the range
    // before the dry side, so a 900 m crest shelters it; a 300 m one doesn't, and neither does the range on the far side.
    let clash = |crest: f64, ridge_x: f64| {
        let region = |name: &str, climate: &str, x0: f64, x1: f64| {
            json!({"name": name, "biome": "meadow", "base": 40, "relief": 30, "scale": 1.2, "forest": 0.1, "climate": climate,
                   "polygon": [[x0, -11], [x1, -11], [x1, 11], [x0, 11]]})
        };
        let mut d = design(arc(0.0, TAU), vec![region("Ice", "alpine", -11.0, 0.0), region("Dry", "canyon", 0.0, 11.0)]);
        d["ridges"] = json!([{"name": "Sierra", "slope": 300, "line": [[ridge_x, -9, crest], [ridge_x, 9, crest]]}]);
        errors(&lint(&d), "climate-buffer").len()
    };
    assert_eq!(clash(900.0, -0.5), 0);
    assert_eq!(clash(300.0, -0.5), 1);
    assert_eq!(clash(900.0, 5.0), 1);
}

#[test]
fn an_arm_on_a_narrow_neck_is_an_appendage() {
    let r = radius(0.0);
    let mut coast = arc(0.02, TAU - 0.02);
    for p in [(r, -0.4), (r + 3.0, -0.4), (r + 3.0, -2.0), (r + 7.0, -2.0), (r + 7.0, 2.0), (r + 3.0, 2.0), (r + 3.0, 0.4), (r, 0.4)] {
        coast.insert(0, json!([p.0, p.1, "cliff", 30]));
    }
    coast.rotate_left(8);
    coast.reverse();
    let found = lint(&design(coast, wedges()));
    let arms = errors(&found, "appendage");
    assert_eq!(arms.len(), 1, "{arms:#?}");
    assert!(arms[0].at.0 > r - 0.5 && arms[0].at.0 < r + 3.5 && arms[0].at.1.abs() < 0.5, "on the neck: {:?}", arms[0].at);
    assert!(arms[0].message.contains("0.80 km neck"));
}

#[test]
fn a_thin_spit_is_a_ribbon() {
    let a = PI / 2.0;
    let r = radius(a);
    let mut coast = arc(0.0, a - 0.02);
    coast.extend([json!([0.15, r, "beach"]), json!([0.15, r + 3.0, "beach"]), json!([-0.15, r + 3.0, "beach"]), json!([-0.15, r, "beach"])]);
    coast.extend(arc(a + 0.02, TAU));
    let found = lint(&design(coast, wedges()));
    let ribbons = errors(&found, "ribbon");
    assert_eq!(ribbons.len(), 1, "{ribbons:#?}");
    assert!(ribbons[0].at.1 > r && ribbons[0].at.0.abs() < 0.3);
}

/// The island with a round lagoon behind a channel `mouth` km wide on its west side.
fn lagoon(mouth: f64) -> Value {
    let r = radius(PI);
    let half = mouth / 2.0;
    let mut coast = arc(0.0, PI - half / r);
    coast.push(json!([-r, half, "beach"]));
    let (cx, inner) = (-r + 2.2, 1.2);
    coast.push(json!([cx - (inner * inner - half * half).sqrt(), half, "beach"]));
    let start = PI - (half / inner).asin();
    for k in 1..40 {
        // Round the lagoon clockwise, over its far side, back to the channel.
        let a = start - k as f64 * 2.0 * start / 40.0;
        coast.push(json!([cx + inner * a.cos(), inner * a.sin(), "flat"]));
    }
    coast.push(json!([cx - (inner * inner - half * half).sqrt(), -half, "beach"]));
    coast.push(json!([-r, -half, "beach"]));
    coast.extend(arc(PI + half / r, TAU));
    design(coast, wedges())
}

#[test]
fn a_lagoon_needs_a_wide_mouth() {
    let narrow = lint(&lagoon(0.3));
    let mouths = errors(&narrow, "lagoon-mouth");
    assert_eq!(mouths.len(), 1, "{mouths:#?}");
    assert!(mouths[0].at.0 < -radius(PI) + 1.5, "at the mouth: {:?}", mouths[0].at);
    assert!(errors(&lint(&lagoon(0.9)), "lagoon-mouth").is_empty());
}

#[test]
fn no_kind_of_country_over_a_quarter() {
    let mut regions = wedges();
    regions[1]["biome"] = json!("meadow");
    let found = lint(&design(arc(0.0, TAU), regions));
    let shares = errors(&found, "share");
    assert_eq!(shares.len(), 1);
    assert!(shares[0].subject == "meadow" && shares[0].message.contains("Wedge 0"));
}

#[test]
fn clashing_climates_need_a_buffer() {
    let mut regions = wedges();
    regions[0]["climate"] = json!("jungle");
    for k in 1..5 {
        regions[k]["climate"] = json!("mediterranean");
    }
    // Warm country between the tropics and the rest is the buffer.
    assert!(errors(&lint(&design(arc(0.0, TAU), regions.clone())), "climate-buffer").is_empty());
    regions[2]["climate"] = json!("alpine");
    let found = lint(&design(arc(0.0, TAU), regions));
    let clash = errors(&found, "climate-buffer");
    assert_eq!(clash.len(), 1, "{clash:#?}");
    assert!(clash[0].subject.contains("alpine") && clash[0].subject.contains("jungle"));
}

#[test]
fn real_windows_keep_a_kilometre_apart() {
    let mut coast = arc(0.0, TAU);
    let n = coast.len();
    let tag = |coast: &mut Vec<Value>, range: std::ops::Range<usize>, name: &str| {
        for k in range {
            coast[k].as_array_mut().unwrap().push(json!({"real": name}));
        }
    };
    tag(&mut coast, 0..10, "Gulf");
    tag(&mut coast, 12..20, "Gate");
    let close = lint(&design(coast.clone(), wedges()));
    assert_eq!(errors(&close, "window-spacing").len(), 1);
    let mut coast = arc(0.0, TAU);
    tag(&mut coast, 0..10, "Gulf");
    tag(&mut coast, n / 2..n / 2 + 8, "Gate");
    assert!(errors(&lint(&design(coast, wedges())), "window-spacing").is_empty());
}

#[test]
fn a_smooth_round_region_is_a_blob() {
    let mut regions = wedges();
    let ellipse: Vec<Value> = (0..24).map(|k| k as f64 * TAU / 24.0).map(|a| json!([2.0 + 2.5 * a.cos(), 1.0 + 1.6 * a.sin()])).collect();
    regions.push(json!({"name": "Round Wood", "biome": "forest", "base": 40, "relief": 60, "scale": 1.5, "forest": 0.8, "polygon": ellipse}));
    let found = lint(&design(arc(0.0, TAU), regions));
    let blobs = errors(&found, "blob");
    assert_eq!(blobs.len(), 1, "{blobs:#?}");
    assert_eq!(blobs[0].subject, "Round Wood");
}

#[test]
fn gravel_makes_loops_and_keeps_clear_of_junctions() {
    let mut doc = island();
    doc["junctions"] = json!([
        {"id": "a", "name": "A", "x": -2.0, "y": 0.0}, {"id": "b", "name": "B", "x": 2.0, "y": 0.0},
        {"id": "c", "name": "C", "x": 0.0, "y": 0.08}, {"id": "d", "name": "D", "x": 0.0, "y": 3.0}
    ]);
    doc["roads"] = json!([
        {"name": "Track", "class": "lane", "from": "a", "to": "b", "path": [[0.0, 0.0]], "sectors": [[0, 1, "gravel"]]},
        {"name": "Lane", "class": "lane", "from": "b", "to": "d", "path": []},
        {"name": "Other", "class": "lane", "from": "c", "to": "d", "path": []}
    ]);
    let found = lint(&doc);
    let gravel = errors(&found, "gravel");
    assert_eq!(gravel.len(), 2, "{gravel:#?}");
    assert!(gravel.iter().any(|f| f.message.contains("dead end") && f.message.contains("ends at A")));
    assert!(gravel.iter().any(|f| f.message.contains("80 m from C")));
}
