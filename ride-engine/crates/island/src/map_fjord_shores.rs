//! A fjord's open shores: the coast either side of its mouth roughened into headlands and coves, tapered near roads
//! and landmarks,
//! and the grade check that refuses a fjord that would put a road over its grade.
use crate::edit::R;
use crate::json::{Json, Step};
use crate::map_apply::coast_rows;
use crate::map_badlands_geo::{len, road_lines, sub, to_segment};

type V = (f64, f64);

/// Distances from a road or landmark, km, inside which the roughening's headlands and coves are held to nothing, then to a
/// third; past the second, full size.
const HELD: f64 = 0.5;
const TAPERED: f64 = 1.5;

/// The open coast `reach` km on from each of the mouth's ends (`back`: running back round the ring) roughened at
/// 450 m, 150 m within 1.5 km of a road or landmark and not at all within 500 m, each band a stretch of its own whose ends stay
/// put; a stretch that can't be roughened without crossing itself is left as it was.
pub fn roughen(doc: &mut Json, cpath: &[Step], islet: Option<&str>, ends: [(V, bool); 2], reach: f64, seed: i64, character: &str) {
    let roads = road_lines(doc);
    let marks: Vec<V> = crate::lookup::list(doc, "landmarks").iter().filter_map(|m| m.get("point")?.numbers_of().filter(|v| v.len() >= 2).map(|v| (v[0], v[1]))).collect();
    let road_d = |p: V| roads.iter().flat_map(|r| r.windows(2).map(|w| to_segment(p, w[0], w[1])).chain(r.iter().map(|q| len(sub(p, *q))))).chain(marks.iter().map(|q| len(sub(p, *q)))).fold(f64::MAX, f64::min);
    let band = |p: V| match road_d(p) {
        d if d < HELD => 0,
        d if d < TAPERED => 1,
        _ => 2,
    };
    let mut runs: Vec<(V, V, f64)> = Vec::new();
    for (end, back) in ends {
        let rows = coast_rows(doc, cpath).to_vec();
        let n = rows.len();
        let pt = |i: usize| rows[i].numbers_of().map(|v| (v[0], v[1])).unwrap_or_default();
        let Some(i) = (0..n).find(|&i| len(sub(pt(i), end)) < 1e-3) else { continue };
        let (mut j, mut run) = (i, 0.0);
        let mut stretch = vec![pt(i)];
        for _ in 0..n / 3 {
            let k = if back { (j + n - 1) % n } else { (j + 1) % n };
            run += len(sub(pt(k), pt(j)));
            j = k;
            stretch.push(pt(k));
            if run >= reach {
                break;
            }
        }
        if back {
            stretch.reverse();
        }
        // Runs of one band, in ring order, each ending on the next's first point, which stays put.
        let bands: Vec<u8> = stretch.iter().map(|p| band(*p)).collect();
        let mut start = 0;
        while start + 1 < stretch.len() {
            let mut end = start + 1;
            while end + 1 < stretch.len() && bands[end] == bands[start] {
                end += 1;
            }
            if bands[start] > 0 {
                runs.push((stretch[start], stretch[end], if bands[start] == 1 { 150.0 } else { 450.0 }));
            }
            start = end;
        }
    }
    for (p, q, amplitude) in runs {
        let rows = coast_rows(doc, cpath);
        let find = |v: V| rows.iter().position(|r| r.numbers_of().is_some_and(|w| len(sub((w[0], w[1]), v)) < 1e-6));
        let (Some(from), Some(to)) = (find(p), find(q)) else { continue };
        let mut args = vec![("from", Json::num(from as f64)), ("to", Json::num(to as f64)), ("seed", Json::num(seed as f64)), ("character", Json::str(character)), ("amplitude", Json::num(amplitude))];
        if let Some(islet) = islet {
            args.push(("islet", Json::str(islet)));
        }
        let _ = crate::map_roughen::apply(&Json::object(args), doc);
    }
}

/// The area a fjord's ground changes over, km: its basins' lines and `margin` round them.
pub fn area(doc: &Json, name: &str, margin: f64) -> (V, V) {
    let pts: Vec<V> = crate::lookup::list(doc, "basins")
        .iter()
        .filter(|b| b.str_at("name").is_some_and(|n| n == name || n.starts_with(&format!("{name} arm "))))
        .flat_map(|b| b.get("line").and_then(Json::as_array).cloned().unwrap_or_default())
        .filter_map(|p| p.numbers_of().map(|v| (v[0], v[1])))
        .collect();
    let (lo, hi) = pts.iter().fold(((f64::MAX, f64::MAX), (f64::MIN, f64::MIN)), |(lo, hi), p| ((lo.0.min(p.0), lo.1.min(p.1)), (hi.0.max(p.0), hi.1.max(p.1))));
    ((lo.0 - margin, lo.1 - margin), (hi.0 + margin, hi.1 + margin))
}

/// Each road's steepest grade within `area` (km, less half a km so the drafted ground is whole), its cap, and whether
/// it runs over the sea off a bridge there.
fn roads_in(doc: &Json, area: (V, V)) -> R<Vec<(String, f64, f64, bool)>> {
    if crate::lookup::list(doc, "roads").is_empty() {
        return Ok(vec![]);
    }
    let design = crate::editor::decode(doc)?;
    let extent = world::land::Extent { min_x: area.0 .0 * 1000.0, min_y: area.0 .1 * 1000.0, max_x: area.1 .0 * 1000.0, max_y: area.1 .1 * 1000.0 };
    let p = crate::preview::draft(doc, extent, world::land::STEP)?;
    let within = |x: f64, y: f64| x > extent.min_x + 500.0 && x < extent.max_x - 500.0 && y > extent.min_y + 500.0 && y < extent.max_y - 500.0;
    Ok(p.roads
        .iter()
        .map(|road| {
            let s = &road.samples;
            let g = s.windows(2).filter(|w| within(w[0].x, w[0].y) && within(w[1].x, w[1].y)).map(|w| (w[1].elevation_m - w[0].elevation_m).abs() / (w[1].x - w[0].x).hypot(w[1].y - w[0].y).max(1.0)).fold(0.0, f64::max);
            let wet = (0..s.len()).any(|i| within(s[i].x, s[i].y) && !road.is_bridge(i as f64 * world::route::SPACING) && p.ground(s[i].x, s[i].y) <= world::land::SEA_LEVEL);
            (road.name.clone(), g, design.roads[road.id].max_grade, wet)
        })
        .collect())
}

/// Refused, naming them, when roads that were within their grade and on land before go over it or into the sea after.
pub fn check_grades(before: &Json, after: &Json, area: (V, V)) -> R<()> {
    let (was, now) = (roads_in(before, area)?, roads_in(after, area)?);
    let mut worse: Vec<String> = Vec::new();
    for (n, g, cap, wet) in &now {
        let old = was.iter().find(|b| &b.0 == n);
        if *wet && old.is_none_or(|b| !b.3) {
            worse.push(format!("{n} (into the sea)"));
        } else if *g > cap + 0.01 && old.is_none_or(|b| *g > b.1 + 0.005) {
            worse.push(format!("{n} ({:.0}%)", g * 100.0));
        }
    }
    if worse.is_empty() {
        return Ok(());
    }
    Err(format!("fjord: {} would go over {} grade or off the land; move the fjord or its mouth further off, lower its walls, or take shores=0", worse.join(", "), if worse.len() > 1 { "their" } else { "its" }))
}
