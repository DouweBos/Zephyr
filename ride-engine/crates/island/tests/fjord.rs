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
    // Two arms, each with its own basin; the fjord's walls rise toward its head, two hanging valleys; no ridges.
    let names: Vec<&str> = doc["basins"].as_array().unwrap().iter().map(|b| b["name"].as_str().unwrap()).collect();
    assert_eq!(names, ["Longfjord", "Longfjord arm 1", "Longfjord arm 2"]);
    let walls: Vec<f64> = basin["walls"].as_array().unwrap().iter().map(|v| v.as_f64().unwrap()).collect();
    assert!(walls[1] > walls[0] * 1.3 && walls[2] >= 5.0, "{walls:?}");
    assert_eq!(basin["hanging"].as_array().unwrap().len(), 2);
    assert!(doc["ridges"].as_array().unwrap().is_empty());
    // Each arm curves off its chord and tapers toward its end.
    for arm in &doc["basins"].as_array().unwrap()[1..] {
        let line = points(&arm["line"]);
        let (a, b) = (line[0], *line.last().unwrap());
        let chord = (b.0 - a.0).hypot(b.1 - a.1);
        let off = line.iter().map(|p| to_segment(*p, a, b)).fold(0.0, f64::max);
        let n = line.len();
        let (near, far) = (to_coast(&coast, line[n / 4]), to_coast(&coast, line[n * 17 / 20]));
        assert!(off > chord * 0.05 && far < near * 0.75, "{}: bows {off:.2} off {chord:.2} km, half width {near:.2} → {far:.2}", arm["name"]);
    }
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
    assert!(walls.iter().all(|&w| w > 250.0), "walls {walls:?}");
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

/// Out from the fjord's centre across it at a share of its length, on one side: the ground every 25 m from the shore
/// out to 10 km, or none where that runs near an arm or a hanging valley.
fn across(e: &Editor, share: f64, side: f64) -> Option<Vec<f64>> {
    let doc = e.document.to_serde();
    let basins = doc["basins"].as_array().unwrap();
    let centre = points(&basins[0]["line"]);
    let k = ((centre.len() - 1) as f64 * share) as usize;
    let (a, b) = (centre[k], centre[k + 1]);
    let l = (b.0 - a.0).hypot(b.1 - a.1);
    let out = (-(b.1 - a.1) / l * side, (b.0 - a.0) / l * side);
    let ground = land(e);
    let h = |s: f64| ground.height((a.0 + out.0 * s) * 1000.0, (a.1 + out.1 * s) * 1000.0);
    let shore = (0..200).map(|i| i as f64 * 0.01).find(|s| h(*s) > 0.0)?;
    let ray: Vec<(f64, f64)> = (0..=400).map(|i| shore + i as f64 * 0.025).map(|s| (a.0 + out.0 * s, a.1 + out.1 * s)).collect();
    let near: Vec<Vec<(f64, f64)>> = basins[1..].iter().map(|b| points(&b["line"])).chain(basins[0]["hanging"].as_array().unwrap().iter().map(|v| points(&v["line"]))).collect();
    let close = |p: (f64, f64)| near.iter().any(|l| l.windows(2).any(|w| to_segment(p, w[0], w[1]) < 1.2));
    if ray[..60].iter().any(|p| close(*p)) {
        return None;
    }
    Some(ray.iter().map(|p| ground.height(p.0 * 1000.0, p.1 * 1000.0)).collect())
}

#[test]
fn a_fjords_walls_rise_straight_from_the_water_into_high_ground_that_blends_out() {
    let e = carved();
    let doc = e.document.to_serde();
    let walls: Vec<f64> = doc["basins"][0]["walls"].as_array().unwrap().iter().map(|v| v.as_f64().unwrap()).collect();
    let mut seen = 0;
    let mut tops = vec![];
    for share in (3..=17).map(|k| k as f64 * 0.05) {
        for side in [1.0, -1.0] {
            let Some(ray) = across(&e, share, side) else { continue };
            seen += 1;
            let top = ray[..40].iter().copied().fold(f64::MIN, f64::max);
            tops.push((share, top));
            // Steep from the water: most of the wall's height within 400 m, no shelf at the shore.
            assert!(ray[16] > 0.6 * top && ray[4] > 0.2 * top, "at {share} {side}: {:.0} m at 100 m, {:.0} at 400 m, top {top:.0}", ray[4], ray[16]);
            // No ledge or trough: up from the water the ground never dips and climbs out again within 1.5 km.
            let smooth: Vec<f64> = (0..60usize).map(|k| ray[k.saturating_sub(1)..=k + 1].iter().sum::<f64>() / ray[k.saturating_sub(1)..=k + 1].len() as f64).collect();
            let dip = (1..60).map(|k| smooth[..k].iter().copied().fold(f64::MIN, f64::max).min(smooth[k..].iter().copied().fold(f64::MIN, f64::max)) - smooth[k]).fold(0.0, f64::max);
            assert!(dip < 12.0, "a {dip:.0} m trough behind the wall at {share} {side}");
            // The high ground falls back to the land's own over kilometres, never in a step (near the mouth it comes
            // down toward the open coast sooner).
            let steepest = (80..400).map(|k| ray[k - 10] - ray[k]).fold(f64::MIN, f64::max);
            let held = if share < 0.3 { 0.45 } else { 0.6 };
            assert!(steepest < 90.0 && ray[400] < 0.35 * top && ray[60] > 0.75 * top && ray[100] > held * top, "at {share} {side}: falls {steepest:.0} m in 250 m; {:.0} m at 1.5 km, {:.0} at 2.5, {:.0} at 10", ray[60], ray[100], ray[400]);
        }
    }
    assert!(seen >= 6, "{seen} clear rays");
    // Higher toward the head.
    let first = tops.iter().filter(|t| t.0 <= 0.35).map(|t| t.1).fold(f64::MIN, f64::max);
    let last = tops.iter().filter(|t| t.0 >= 0.6).map(|t| t.1).fold(f64::MIN, f64::max);
    assert!(last > first + 60.0 && last > walls[0], "{tops:?}");
}

#[test]
fn a_fjords_hanging_valleys_are_u_valleys_whose_floors_end_high_over_the_water() {
    let e = carved();
    let doc = e.document.to_serde();
    let ground = land(&e);
    let h = |p: (f64, f64)| ground.height(p.0 * 1000.0, p.1 * 1000.0);
    for v in doc["basins"][0]["hanging"].as_array().unwrap() {
        let line = points(&v["line"]);
        let floor = v["floor"].as_f64().unwrap();
        let at = |u: f64| {
            let f = u * (line.len() - 1) as f64;
            let (k, t) = ((f as usize).min(line.len() - 2), f.fract());
            (line[k].0 + (line[k + 1].0 - line[k].0) * t, line[k].1 + (line[k + 1].1 - line[k].1) * t)
        };
        // Up its line from the shore: the wall climbs to the floor, then the floor runs on level, high over the water.
        let mid = h(at(0.45));
        assert!(mid > 200.0 && (mid - floor).abs() < 60.0, "floor {mid:.0} m, asked {floor}");
        assert!(h(at(0.0)) < floor * 0.5, "the lip: {:.0} m at the shore", h(at(0.0)));
        // Across it: a flat floor between steep sides rising to the high ground.
        let (a, b) = (at(0.4), at(0.5));
        let l = (b.0 - a.0).hypot(b.1 - a.1);
        let side = (-(b.1 - a.1) / l, (b.0 - a.0) / l);
        let c = at(0.45);
        let off = |k: f64| h((c.0 + side.0 * k, c.1 + side.1 * k));
        let half = v["width"].as_f64().unwrap() / 2.0;
        assert!((off(0.1) - mid).abs() < 25.0 && (off(-0.1) - mid).abs() < 25.0, "floor across {:.0} {mid:.0} {:.0}", off(-0.1), off(0.1));
        assert!(off(half) - mid > 120.0 && off(-half) - mid > 120.0, "sides {:.0} {:.0} over {mid:.0}", off(-half), off(half));
    }
}

#[test]
fn a_fjords_high_ground_has_no_crease_off_a_bend() {
    let ground = land(&carved());
    // Off the inside of the fjord's bend (south of the south arm) the nearest point of its line jumps from one reach
    // to the other; the high ground there must not show it as a crease. Heights are averaged along each transect's
    // cross line, so the land's own bumps even out while a crease, running straight, stays.
    let h = |x: f64, y: f64| ground.height(x * 1000.0, y * 1000.0);
    for y in [-4.5, -5.5, -6.5] {
        let at = |x: f64| (-4..=4).map(|k| h(x, y + 0.08 * k as f64)).sum::<f64>() / 9.0;
        let row: Vec<f64> = (0..=60).map(|i| at(3.4 + i as f64 * 0.05)).collect();
        let bends: Vec<f64> = (2..59).map(|i| (row[i + 2] - 2.0 * row[i] + row[i - 2]).abs()).collect();
        let mut sorted = bends.clone();
        sorted.sort_by(f64::total_cmp);
        let (worst, typical) = (sorted[sorted.len() - 1], sorted[sorted.len() / 2]);
        assert!(worst < 3.0 * typical + 2.0, "at y {y}: the slope turns {worst:.1} m over 100 m, {typical:.1} typically");
    }
}

#[test]
fn a_fjords_high_ground_meets_the_open_coast_in_headlands_not_a_wall() {
    let before = points(&square()["coast"]);
    let e = carved();
    let doc = e.document.to_serde();
    let coast = points(&doc["coast"]);
    let ground = land(&e);
    let h = |p: (f64, f64)| ground.height(p.0 * 1000.0, p.1 * 1000.0);
    let walls: Vec<f64> = doc["basins"][0]["walls"].as_array().unwrap().iter().map(|v| v.as_f64().unwrap()).collect();
    // The open coast either side of the mouth is worn into headlands and coves, off the straight line it ran.
    let near: Vec<(f64, f64)> = coast.iter().copied().filter(|p| p.0 > 11.0 && (1.5..6.0).contains(&p.1.abs())).collect();
    assert!(near.iter().map(|p| (p.0 - 12.0).abs()).fold(0.0, f64::max) > 0.15, "{near:?}");
    assert!(before.len() < coast.len());
    // Its corners are round: within 800 m of the mouth no turn of the coast is sharper than 50°.
    let mouth = (12.0, 0.0);
    let turn = (1..coast.len() - 1)
        .filter(|&i| (coast[i].0 - mouth.0).hypot(coast[i].1 - mouth.1) < 1.6 && (coast[i].0 - mouth.0).abs() < 0.8)
        .map(|i| {
            let (a, b) = ((coast[i].0 - coast[i - 1].0, coast[i].1 - coast[i - 1].1), (coast[i + 1].0 - coast[i].0, coast[i + 1].1 - coast[i].1));
            (a.0 * b.1 - a.1 * b.0).atan2(a.0 * b.0 + a.1 * b.1).abs().to_degrees()
        })
        .fold(0.0, f64::max);
    assert!(turn < 50.0, "a corner turning {turn:.0}°");
    // Along the open coast the high ground comes down over a km or more: 300 m in it stands well under the walls.
    for y in [-5.0, -4.0, -3.0, 3.0, 4.0, 5.0] {
        let x = coast.iter().filter(|p| p.0 > 10.0 && (p.1 - y).abs() < 0.5).map(|p| p.0).fold(12.0, f64::min);
        let inland = h((x - 0.3, y));
        assert!(inland < 0.5 * walls[0], "{inland:.0} m 300 m in from the coast at y {y}");
    }
}

#[test]
fn a_town_at_a_fjords_head_keeps_its_level_under_lower_high_ground() {
    let mut e = Editor::new(&serde_json::to_string_pretty(&square()).unwrap(), None).unwrap();
    e.apply(&edit("add-flat", r#"{"name": "Fjordhead", "x": 0.3, "y": -2.55, "inner": 0.2, "outer": 0.5, "level": 6}"#)).unwrap();
    e.apply(&edit("fjord", FJORD)).unwrap();
    let ground = land(&e);
    let h = |x: f64, y: f64| ground.height((0.3 + x) * 1000.0, (-2.55 + y) * 1000.0);
    let round = |r: f64| (0..16).map(move |k| k as f64 * std::f64::consts::TAU / 16.0).map(move |a| (r * a.cos(), r * a.sin()));
    // The town's flat stays at its level wherever it's land.
    for (x, y) in std::iter::once((0.0, 0.0)).chain(round(0.1)).chain(round(0.2)) {
        let v = h(x, y);
        assert!(v < 0.0 || (v - 6.0).abs() < 8.0, "{v:.0} m at ({x}, {y}) in the flat");
    }
    // The walls come down to it: a km out the ground stands under 200 m, where without the town they'd be 500.
    let near: Vec<f64> = round(1.0).map(|(x, y)| h(x, y)).filter(|v| *v > 0.0).collect();
    assert!(!near.is_empty() && near.iter().all(|v| *v < 200.0), "{near:?}");
}

#[test]
fn remove_basin_takes_a_fjords_basins_off_by_name_or_index() {
    let names = |e: &Editor| e.document.to_serde()["basins"].as_array().unwrap().iter().map(|b| b["name"].as_str().unwrap().to_string()).collect::<Vec<_>>();
    // By name, its arms go with it, so the fjord can be carved again under that name.
    let mut e = carved();
    e.apply(&edit("remove-basin", r#"{"basin": "Longfjord"}"#)).unwrap();
    assert!(names(&e).is_empty(), "{:?}", names(&e));
    // By index, or keeping the arms.
    let mut e = carved();
    e.apply(&edit("remove-basin", r#"{"basin": 2}"#)).unwrap();
    assert_eq!(names(&e), ["Longfjord", "Longfjord arm 1"]);
    e.apply(&edit("remove-basin", r#"{"basin": "Longfjord", "arms": false}"#)).unwrap();
    assert_eq!(names(&e), ["Longfjord arm 1"]);
    for (args, says) in [(r#"{"basin": "Nowhere"}"#, "no basin called"), (r#"{"basin": 7}"#, "no basin 7")] {
        let err = e.apply(&edit("remove-basin", args)).unwrap_err();
        assert!(err.contains(says), "{args}: {err}");
    }
    assert!(Edit::new("remove-basin", &Json::parse("{}").unwrap()).is_err());
}

/// The square with a road along the fjord's south shore (and a lighthouse on it), or along both.
fn shored(both: bool) -> Value {
    let mut d = square();
    d["junctions"] = json!([{"id": "a", "name": "A", "x": 10.5, "y": -1.7}, {"id": "b", "name": "B", "x": 0.5, "y": -3.2}, {"id": "c", "name": "C", "x": 10.5, "y": 1.6}, {"id": "d", "name": "D", "x": 0.5, "y": 1.6}]);
    d["roads"] = json!([{"name": "Fjord Shore", "from": "a", "to": "b", "class": "country", "path": [[8, -1.6], [5, -1.5], [3, -2.2], [1.5, -3.0]]}]);
    if both {
        d["roads"].as_array_mut().unwrap().push(json!({"name": "North Shore", "from": "c", "to": "d", "class": "country", "path": [[8, 1.6], [5, 1.5], [3, 1.2]]}));
    }
    d["landmarks"] = json!([{"kind": "lighthouse", "name": "Fjord Light", "point": [6.5, 1.9], "heading": 0}]);
    d
}

#[test]
fn a_fjords_arms_find_room_clear_of_roads_and_landmarks_or_say_what_is_in_the_way() {
    let mut e = Editor::new(&serde_json::to_string_pretty(&shored(false)).unwrap(), None).unwrap();
    e.apply(&edit("fjord", FJORD)).unwrap();
    let doc = e.document.to_serde();
    let road = points(&doc["roads"][0]["path"]);
    let light = (6.5, 1.9);
    let clearance = |arm: &Value| {
        let line = points(&arm["line"]);
        let to_road = line.iter().map(|p| road.windows(2).map(|w| to_segment(*p, w[0], w[1])).fold(f64::MAX, f64::min)).fold(f64::MAX, f64::min);
        let to_light = line.iter().map(|p| (p.0 - light.0).hypot(p.1 - light.1)).fold(f64::MAX, f64::min);
        to_road.min(to_light) - arm["width"].as_f64().unwrap() / 2.0
    };
    // Where the seed alone puts them, one would run over the road or the light.
    let free = carved().document.to_serde();
    assert!(free["basins"].as_array().unwrap()[1..].iter().any(|a| clearance(a) < 0.3));
    let arms: Vec<&Value> = doc["basins"].as_array().unwrap()[1..].iter().collect();
    assert_eq!(arms.len(), 2);
    for arm in arms {
        let line = points(&arm["line"]);
        let half = arm["width"].as_f64().unwrap() / 2.0;
        let to_road = line.iter().map(|p| road.windows(2).map(|w| to_segment(*p, w[0], w[1])).fold(f64::MAX, f64::min)).fold(f64::MAX, f64::min);
        let to_light = line.iter().map(|p| (p.0 - light.0).hypot(p.1 - light.1)).fold(f64::MAX, f64::min);
        assert!(to_road > half + 0.3 && to_light > half + 0.3, "{}: {to_road:.2} km from the road, {to_light:.2} from the light", arm["name"]);
    }
    // With roads along both shores no arm fits, and it says what is in the way.
    let mut e = Editor::new(&serde_json::to_string_pretty(&shored(true)).unwrap(), None).unwrap();
    let err = e.apply(&edit("fjord", FJORD)).unwrap_err();
    assert!(err.contains("arms=0") && err.contains("Fjord Shore") && err.contains("North Shore"), "{err}");
    e.apply(&edit("fjord", &FJORD.replace("\"seed\": 3", "\"seed\": 3, \"arms\": 0"))).unwrap();
}

/// The square with a road `path` between two junctions at its ends.
fn with_road(path: &[(f64, f64)]) -> Value {
    let mut d = square();
    let (a, b) = (path[0], path[path.len() - 1]);
    d["junctions"] = json!([{"id": "a", "name": "A", "x": a.0, "y": a.1}, {"id": "b", "name": "B", "x": b.0, "y": b.1}]);
    d["roads"] = json!([{"name": "Head Road", "from": "a", "to": "b", "class": "country", "path": path[1..path.len() - 1].iter().map(|p| json!([p.0, p.1])).collect::<Vec<_>>()}]);
    d
}

#[test]
fn a_fjords_shores_taper_near_roads_and_landmarks_and_a_road_it_would_break_is_named() {
    // A road along the open coast 400 m in, north of the mouth: the coast by it keeps its line, further off it's
    // roughened as before, and the fjord is carved.
    let road = [(11.6, 1.8), (11.6, 3.0), (11.6, 4.0)];
    let mut d = with_road(&road);
    d["landmarks"] = json!([{"kind": "lighthouse", "name": "Head Light", "point": [11.7, -3.0], "heading": 0}]);
    let mut e = Editor::new(&serde_json::to_string_pretty(&d).unwrap(), None).unwrap();
    e.apply(&edit("fjord", FJORD)).unwrap();
    let coast = points(&e.document.to_serde()["coast"]);
    let by_road: Vec<&(f64, f64)> = coast.iter().filter(|p| p.0 > 10.0 && (2.2..3.6).contains(&p.1)).collect();
    assert!(!by_road.is_empty() && by_road.iter().all(|p| (p.0 - 12.0).abs() < 0.02), "{by_road:?}");
    // So does the coast by a lighthouse south of it; past both it's roughened as before.
    let by_light: Vec<&(f64, f64)> = coast.iter().filter(|p| p.0 > 10.0 && (-3.3..-2.7).contains(&p.1)).collect();
    assert!(!by_light.is_empty() && by_light.iter().all(|p| (p.0 - 12.0).abs() < 0.02), "{by_light:?}");
    let off: Vec<&(f64, f64)> = coast.iter().filter(|p| p.0 > 10.0 && ((5.0..6.0).contains(&p.1) || (-6.0..-4.6).contains(&p.1))).collect();
    assert!(off.iter().map(|p| (p.0 - 12.0).abs()).fold(0.0, f64::max) > 0.1, "{off:?}");
    // A road the fjord would cut across: refused, named with its grade, and nothing changed.
    let steep = with_road(&[(6.0, -4.0), (6.0, 0.0), (6.0, 4.0)]);
    let mut e = Editor::new(&serde_json::to_string_pretty(&steep).unwrap(), None).unwrap();
    let err = e.apply(&edit("fjord", FJORD)).unwrap_err();
    assert!(err.contains("Head Road (into the sea)"), "{err}");
    assert!(e.document.to_serde()["basins"].as_array().is_none_or(|b| b.is_empty()));
}

#[test]
fn the_render_draws_a_rough_shore_where_the_coast_is_not_a_post_apart_off_it() {
    let e = carved();
    let p = island::preview::make(&e.document).unwrap();
    // Within 60 m of the coast, the ground drawn is land on the land side and water on the sea side, a few metres
    // from the line at most; the grid's posts read alone step a post apart off it along the rough shore.
    let (mut drawn, mut posts, mut near) = (0, 0, 0);
    for i in 0..=800 {
        for j in 0..=400 {
            let (x, y) = (1000.0 + i as f64 * 10.0, -3000.0 + j as f64 * 10.0);
            let d = p.land.inland(x, y);
            if !(8.0..60.0).contains(&d.abs()) {
                continue;
            }
            near += 1;
            drawn += usize::from((island::render_shore::drawn(&p, x, y) > 0.0) != (d > 0.0));
            posts += usize::from((p.ground(x, y) > 0.0) != (d > 0.0));
        }
    }
    assert!(near > 1000, "{near} points by the shore");
    assert_eq!(drawn, 0, "{drawn} of {near} points drawn on the wrong side of the coast");
    assert!(posts > 20, "the posts alone put {posts} of {near} on the wrong side: the test no longer bites");
}
