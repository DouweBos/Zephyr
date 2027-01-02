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

/// Rises and falls of over `by` metres along a line beside the crest, 100 m at a time.
fn bumps(e: &Editor, from: (f64, f64), to: (f64, f64), by: f64) -> usize {
    let land = ground(e);
    let h: Vec<f64> = (0..=80).map(|k| k as f64 / 80.0).map(|t| land.height((from.0 + (to.0 - from.0) * t) * 1000.0, (from.1 + (to.1 - from.1) * t) * 1000.0)).collect();
    let (mut turns, mut rising, mut last) = (0, true, h[0]);
    for &v in &h[1..] {
        if (rising && v < last - by) || (!rising && v > last + by) {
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
    // One spur a side per 1.2 km of crest, each with a branch or two.
    let spurs = ridges.iter().filter(|r| r["name"].as_str().unwrap().chars().last().unwrap().is_ascii_digit()).count();
    assert_eq!(spurs, 2 * 7);
    assert!(ridges.len() > 1 + 2 * 2 * 7, "{}", ridges.len());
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
    // A kilometre off the crest, the rod's flank only wobbles and the range's crosses spurs and gullies, rising and
    // falling 60 m or more (100–300 m).
    let legs = [((-3.5, -1.8), (0.0, -0.5)), ((0.0, -0.5), (3.5, -1.5))];
    let (r, g) = (legs.iter().map(|(a, b)| bumps(&rod, *a, *b, 60.0)).sum::<usize>(), legs.iter().map(|(a, b)| bumps(&range, *a, *b, 60.0)).sum::<usize>());
    assert!(r <= 1 && g >= 4, "rod {r}, range {g}");
}

type P = (f64, f64, f64);

fn line(r: &Value) -> Vec<P> {
    r["line"].as_array().unwrap().iter().map(|p| (p[0].as_f64().unwrap(), p[1].as_f64().unwrap(), p[2].as_f64().unwrap())).collect()
}

fn heading(a: P, b: P) -> f64 {
    (b.1 - a.1).atan2(b.0 - a.0).to_degrees()
}

fn turn(a: f64, b: f64) -> f64 {
    ((b - a + 540.0) % 360.0 - 180.0).abs()
}

#[test]
fn a_ranges_spurs_curve_taper_and_branch_and_its_flanks_never_step() {
    let mut range = open();
    range.apply(&edit("add-range", &format!(r#"{{"name": "Spine", "line": {CREST}, "slope": 260, "seed": 3}}"#))).unwrap();
    let doc = range.document.to_serde();
    let ridges = doc["ridges"].as_array().unwrap();
    // Every line bends in gentle arcs, none kinked, and is drawn whole.
    for r in ridges {
        let l = line(r);
        let sharpest = l.windows(3).map(|w| turn(heading(w[0], w[1]), heading(w[1], w[2]))).fold(0.0, f64::max);
        assert!(sharpest < 15.0 && r["whole"] == true, "{} turns {sharpest:.0}° at a point", r["name"]);
    }
    let spurs: Vec<&Value> = ridges[1..].iter().filter(|r| r["name"].as_str().unwrap().chars().last().unwrap().is_ascii_digit()).collect();
    // Spurs curve: most turn over 8° from their first reach to their last.
    let curved = spurs.iter().filter(|r| {
        let l = line(r);
        let n = l.len();
        turn(heading(l[0], l[n / 4]), heading(l[n * 3 / 4], l[n - 1])) > 8.0
    });
    assert!(curved.count() * 2 >= spurs.len(), "few spurs curve");
    // They fall all the way to a nose at about 40% of the crest, standing at about 70% halfway.
    for r in &spurs {
        let l = line(r);
        let (top, mid, foot) = (l[0].2, l[l.len() / 2].2, l[l.len() - 1].2);
        assert!(l.windows(2).all(|w| w[1].2 <= w[0].2) && (0.6..0.85).contains(&(mid / top)) && foot / top < 0.45, "{}: {top:.0} → {mid:.0} → {foot:.0} m", r["name"]);
    }
    // Some longer spurs carry two branches, so the gullies between them fork.
    assert!(ridges.iter().any(|r| r["name"].as_str().unwrap().ends_with('b')));
    // Along the flanks, 20 m at a time, the ground never jumps as a step would (the crest a bend's two segments gave
    // stepped 30–70 m down spurs).
    let land = ground(&range);
    for y in [-2.4, -1.8, 1.9, 2.5] {
        let h: Vec<f64> = (0..=350).map(|k| -3.5 + k as f64 * 0.02).map(|x| land.height(x * 1000.0, y * 1000.0)).collect();
        let jump = h.windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0, f64::max);
        assert!(jump < 15.0, "a {jump:.0} m step in 20 m at y {y}");
    }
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
    assert!(table["edge"]["cliff"].as_f64().unwrap() >= 60.0 && table["edge"]["lines"][0].as_array().unwrap().len() > 20, "a sharp edge along the foot");
    assert!(!doc["ridges"].as_array().unwrap().iter().any(|r| r["name"] == "Tableland rim"), "no rim ridge to stand as a lip");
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

#[test]
fn an_escarpment_edge_only_reshapes_just_a_regions_rim() {
    let mut e = open();
    e.apply(&edit("paint-region", r#"{"name": "Mesa", "biome": "heath", "base": 300, "relief": 20, "polygon": [[0, -2.5], [4, -2.5], [4, 2.5], [0, 2.5]]}"#)).unwrap();
    let regions = |e: &Editor| e.document.to_serde()["regions"].as_array().unwrap().clone();
    let before = regions(&e);
    // The foot runs north to south down the west side, so the table (the Mesa) lies on its left.
    e.apply(&edit("escarpment", r#"{"name": "Mesa", "line": [[0, 2.3], [0, -2.3]], "edgeOnly": true, "seed": 3}"#)).unwrap();
    let after = regions(&e);
    assert_eq!(after.len(), before.len());
    let (old, new) = (before.iter().find(|r| r["name"] == "Mesa").unwrap(), after.iter().find(|r| r["name"] == "Mesa").unwrap());
    for k in ["base", "biome", "relief", "weight", "surface"] {
        assert_eq!(old.get(k), new.get(k), "{k} kept");
    }
    let poly: Vec<(f64, f64)> = new["polygon"].as_array().unwrap().iter().map(|p| (p[0].as_f64().unwrap(), p[1].as_f64().unwrap())).collect();
    // The east side is as it was; the west side is a notched edge cut back into the table, never out past the foot.
    assert!(poly.contains(&(4.0, -2.5)) && poly.contains(&(4.0, 2.5)));
    let west: Vec<&(f64, f64)> = poly.iter().filter(|p| p.0 < 2.0).collect();
    assert!(west.len() > 20 && west.iter().all(|p| p.0 > -0.05), "{west:?}");
    assert!(west.iter().filter(|p| p.0 > 0.4).count() > 3, "re-entrants cut back");
    // The west stretch turns sharp (a cliff and talus instead of the soft blend); no ridge is added.
    let edge = &new["edge"];
    assert_eq!((edge["cliff"].as_f64(), edge["talus"].as_f64()), (Some(90.0), Some(225.0)));
    assert!(edge["lines"][0].as_array().unwrap().iter().all(|p| p[0].as_f64().unwrap() < 2.0));
    assert!(e.document.to_serde()["ridges"].as_array().map_or(true, |r| r.iter().all(|r| r["name"] != "Mesa rim")));
    assert!(e.apply(&edit("escarpment", r#"{"name": "Nowhere", "line": [[0, 0], [0, 1]], "edgeOnly": true}"#)).is_err());
}

/// A table's west rim: its outline points west of x=1.5 (the escarpment's stretch), in order.
fn west_rim(e: &Editor, name: &str) -> Vec<(f64, f64)> {
    let doc = e.document.to_serde();
    let r = doc["regions"].as_array().unwrap().iter().find(|r| r["name"] == name).unwrap().clone();
    r["polygon"].as_array().unwrap().iter().map(|p| (p[0].as_f64().unwrap(), p[1].as_f64().unwrap())).collect()
}

#[test]
fn an_escarpments_rim_breaks_straight_into_the_drop_with_no_lip() {
    let mut e = open();
    e.apply(&edit("paint-region", r#"{"name": "Mesa", "biome": "heath", "base": 400, "relief": 20, "weight": 2, "polygon": [[0, -3], [5, -3], [5, 3], [0, 3]]}"#)).unwrap();
    e.apply(&edit("escarpment", r#"{"name": "Mesa", "line": [[0, 2.8], [0, -2.8]], "edgeOnly": true, "seed": 3}"#)).unwrap();
    let land = ground(&e);
    let ring = west_rim(&e, "Mesa");
    // No wall on the cliff top with a trough behind it, anywhere along the rim.
    let (dip, at) = maps::lip(&land, &ring, 3);
    assert!(dip < 12.0, "a {dip:.0} m trough behind the rim at {at:?}");
    // The cliff changes along the rim: a sheer caprock over its talus in places, stepped ledges in others.
    let (ledged, caprock, seen) = maps::cliff_styles(&land, &ring, 1, |p| p.0 < 1.0);
    assert!(seen >= 20 && ledged * 7 >= seen && caprock * 7 >= seen, "{ledged} ledged and {caprock} caprock of {seen}");
    // The top holds its height to the edge and the drop starts there: most of it within 300 m outside.
    let h = |x: f64, y: f64| land.height(x * 1000.0, y * 1000.0);
    let (x0, y0) = ring.iter().filter(|p| p.0 < 0.2 && p.1.abs() < 1.5).copied().next().unwrap();
    let (top, foot, below) = (h(x0 + 0.08, y0), h(x0 - 1.5, y0), h(x0 - 0.3, y0));
    assert!(top > 380.0 && (top - below) > 0.55 * (top - foot), "top {top:.0}, 300 m out {below:.0}, foot {foot:.0}");
}

#[test]
fn a_table_sharp_along_part_of_its_edge_holds_its_height_where_the_edge_turns_soft() {
    // On open meadow, no other region under the table to pull its soft part down.
    let bare = maps::design(maps::arc(0.0, std::f64::consts::TAU), vec![]);
    let mut e = Editor::new(&serde_json::to_string_pretty(&bare).unwrap(), None).unwrap();
    e.apply(&edit("paint-region", r#"{"name": "Mesa", "biome": "heath", "base": 400, "relief": 0, "weight": 2, "polygon": [[0, -3], [5, -3], [5, 3], [0, 3], [0, 1.5], [0, 0], [0, -1.5]]}"#)).unwrap();
    // Only the west side's southern half turns sharp; the north half stays the soft blend.
    e.apply(&edit("escarpment", r#"{"name": "Mesa", "line": [[0, 0], [0, -2.8]], "edgeOnly": true, "reentrants": 0, "seed": 3}"#)).unwrap();
    let land = ground(&e);
    // A kilometre in, along the side from the sharp stretch past where it ends: level, no trough between the two.
    let row: Vec<f64> = (0..=40).map(|k| land.height(1000.0, -2000.0 + k as f64 * 100.0)).collect();
    let (lo, hi) = row.iter().fold((f64::MAX, f64::MIN), |m, v| (m.0.min(*v), m.1.max(*v)));
    let ends = row[0].min(row[40]);
    assert!(ends - lo < 12.0 && hi - lo < 40.0, "{:?}", row.iter().map(|v| v.round()).collect::<Vec<_>>());
}

/// The steepest 150 m of a road as built, between shares of its length.
fn steepest(e: &Editor, road: &str, from: f64, to: f64) -> f64 {
    let p = island::preview::make(&e.document).unwrap();
    let s = &p.road(road).unwrap().samples;
    let k = (150.0 / world::route::SPACING).round() as usize;
    let (a, b) = (((s.len() as f64 * from) as usize).max(k), (s.len() as f64 * to) as usize);
    (a..b).map(|i| (s[i].elevation_m - s[i - k].elevation_m).abs() / 150.0).fold(0.0, f64::max)
}

#[test]
fn a_tracks_class_sets_its_grade_cap() {
    let mut e = open();
    e.apply(&edit("add-ridge", &format!(r#"{{"name": "Spine", "line": {CREST}, "slope": 260}}"#))).unwrap();
    e.apply(&edit("add-junction", r#"{"id": "foot", "name": "Foot", "x": -1.0, "y": -3.2}"#)).unwrap();
    e.apply(&edit("add-junction", r#"{"id": "col", "name": "Col", "x": 0.0, "y": 0.5}"#)).unwrap();
    e.apply(&edit("add-road", r#"{"name": "Mule Track", "from": "foot", "to": "col", "class": "lane", "sectors": [[0, 1, "gravel"]]}"#)).unwrap();
    // About 13% is needed: held to 10%, a road meets the col with a wall; a doubletrack's is lower; a narrow track climbs
    // it whole (built grades run a point or two over the cap where the profile is smoothed).
    let wall = |e: &Editor| steepest(e, "Mule Track", 0.0, 1.0);
    let road = wall(&e);
    e.apply(&edit("set-track", r#"{"road": "Mule Track", "track": "narrow", "gravel": "chunky"}"#)).unwrap();
    let narrow = wall(&e);
    e.apply(&edit("set-track", r#"{"road": "Mule Track", "track": "doubletrack"}"#)).unwrap();
    let double = wall(&e);
    assert!(road > 0.5 && double > 0.2 && double < road - 0.2 && narrow < 0.17, "road {road:.3}, doubletrack {double:.3}, narrow {narrow:.3}");
    // Past 16% only lanes, and now narrow tracks, may go.
    e.apply(&edit("set-road", r#"{"road": "Mule Track", "class": "country", "maxGrade": 0.2}"#)).unwrap();
    let steep = |e: &Editor| island::validation::check(e).iter().any(|i| i.code == "steep-wall" && i.message.contains("past 16%"));
    assert!(steep(&e));
    e.apply(&edit("set-track", r#"{"road": "Mule Track", "track": "narrow"}"#)).unwrap();
    assert!(!steep(&e));
    e.apply(&edit("set-track", r#"{"road": "Mule Track", "track": "doubletrack"}"#)).unwrap();
    let r = e.document.to_serde()["roads"][0].clone();
    assert_eq!((r["track"].as_str(), r["gravel"].as_str()), (Some("doubletrack"), Some("chunky")));
    e.apply(&edit("set-track", r#"{"road": "Mule Track", "track": null, "gravel": null}"#)).unwrap();
    assert!(e.document.to_serde()["roads"][0].get("track").is_none());
    assert!(Edit::new("set-track", &Json::parse(r#"{"road": "R", "track": "goat"}"#).unwrap()).is_err());
    assert!(Edit::new("set-track", &Json::parse(r#"{"road": "R", "gravel": "mud"}"#).unwrap()).is_err());
}

/// Low fields at 3 m (polder ground) with two knolls of `kind` whose feet overlap.
fn polder(whole: bool) -> Editor {
    let mut d = maps::island();
    d["default"] = serde_json::json!({"biome": "fields", "base": 3, "relief": 1.5, "scale": 0.8, "forest": 0.0});
    d["regions"] = serde_json::json!([]);
    d["ridges"] = serde_json::json!([
        {"name": "West Knoll", "slope": 230, "line": [[-1.2, 0, 160], [-0.6, 0.4, 150]], "whole": whole},
        {"name": "East Knoll", "slope": 230, "line": [[0.6, 0.3, 150], [1.2, -0.2, 160]], "whole": whole},
    ]);
    Editor::new(&serde_json::to_string_pretty(&d).unwrap(), None).unwrap()
}

#[test]
fn low_ground_beside_ridges_never_sinks_below_the_sea() {
    for whole in [false, true] {
        let land = ground(&polder(whole));
        // Round the knolls' feet, where the old blend dipped 2.5 m a ridge, every 40 m.
        let lowest = (0..=150)
            .flat_map(|i| (0..=100).map(move |j| (-3.0 + i as f64 * 0.04, -2.0 + j as f64 * 0.04)))
            .map(|(x, y)| (land.height(x * 1000.0, y * 1000.0), x, y))
            .fold((f64::MAX, 0.0, 0.0), |a, b| if b.0 < a.0 { b } else { a });
        assert!(lowest.0 >= 0.45, "whole {whole}: {:.2} m at ({:.2}, {:.2})", lowest.0, lowest.1, lowest.2);
    }
    // A whole ridge never takes the ground below what it was: round its foot the fields hold their own level.
    let (old, new) = (ground(&polder(false)), ground(&polder(true)));
    let dips = |l: &world::AeoliaLand| (0..=150).flat_map(|i| (0..=8).map(move |j| (-3.0 + i as f64 * 0.04, 0.7 + j as f64 * 0.05))).map(|(x, y)| l.grid.value(x * 1000.0, y * 1000.0, 0)).fold(f64::MAX, f64::min);
    assert!(dips(&new) > dips(&old) + 0.5, "foot {:.2} m whole, {:.2} m before", dips(&new), dips(&old));
}
