//! The network's checks: real windows kept apart, and gravel as a network.
use super::outline::distance_to_line;
use super::{points, Finding, Map};
use crate::locks::{rows, Flags};
use serde_json::Value;

/// Real windows keep this far apart, metres.
pub const WINDOW_GAP_M: f64 = 1000.0;
/// Gravel keeps this far from a junction it doesn't use, metres.
pub const GRAVEL_CLEAR_M: f64 = 150.0;

/// Each real window's land: its coast points, roads, junctions and the points of its regions on land, km.
fn window_points(map: &Map) -> Vec<(String, Vec<(f64, f64)>)> {
    let mut out: Vec<(String, Vec<(f64, f64)>)> = Vec::new();
    let mut add = |name: String, p: Vec<(f64, f64)>| match out.iter_mut().find(|(n, _)| *n == name) {
        Some((_, v)) => v.extend(p),
        None => out.push((name, p)),
    };
    for p in &map.coast {
        if let Some(w) = &p.3.real {
            add(w.clone(), vec![(p.0, p.1)]);
        }
    }
    for r in map.design.roads.iter().filter_map(|r| Flags::of(row(&map.doc, "roads", &r.name)?).real.map(|w| (w, r))) {
        add(r.0, densify(&road_line(map, r.1), 0.1));
    }
    for j in &map.design.junctions {
        if let Some(w) = row(&map.doc, "junctions", &j.id).and_then(|v| Flags::of(v).real) {
            add(w, vec![(j.x, j.y)]);
        }
    }
    for r in &map.design.regions {
        if let Some(w) = row(&map.doc, "regions", &r.name).and_then(|v| Flags::of(v).real) {
            let land: Vec<(f64, f64)> = densify(&points(&r.polygon), 0.1).into_iter().filter(|p| map.is_land(p.0, p.1)).collect();
            add(w, land);
        }
    }
    out
}

fn row<'a>(doc: &'a Value, key: &str, name: &str) -> Option<&'a Value> {
    let id = if key == "junctions" { "id" } else { "name" };
    rows(doc, key).into_iter().find(|r| r.get(id).and_then(Value::as_str) == Some(name))
}

/// A road's line, km: its junctions at either end and its path between.
pub fn road_line(map: &Map, r: &world::design::RoadPlan) -> Vec<(f64, f64)> {
    let at = |id: &str| map.design.junctions.iter().find(|j| j.id == id).map(|j| (j.x, j.y));
    let mut line: Vec<(f64, f64)> = at(&r.from).into_iter().collect();
    line.extend(points(&r.path));
    line.extend(at(&r.to));
    line.dedup();
    line
}

/// Points along a line no more than `step` km apart.
pub fn densify(line: &[(f64, f64)], step: f64) -> Vec<(f64, f64)> {
    let mut out = Vec::new();
    for w in line.windows(2) {
        let n = ((w[1].0 - w[0].0).hypot(w[1].1 - w[0].1) / step).ceil().max(1.0) as usize;
        out.extend((0..n).map(|k| {
            let t = k as f64 / n as f64;
            (w[0].0 + (w[1].0 - w[0].0) * t, w[0].1 + (w[1].1 - w[0].1) * t)
        }));
    }
    out.extend(line.last().copied());
    out
}

pub fn window_spacing(map: &Map) -> Vec<Finding> {
    let windows = window_points(map);
    let mut out = Vec::new();
    for a in 0..windows.len() {
        for b in a + 1..windows.len() {
            let mut best = (f64::INFINITY, (0.0, 0.0));
            for p in &windows[a].1 {
                for q in &windows[b].1 {
                    let d = (p.0 - q.0).hypot(p.1 - q.1) * 1000.0;
                    if d < best.0 {
                        best = (d, ((p.0 + q.0) / 2.0, (p.1 + q.1) / 2.0));
                    }
                }
            }
            if best.0 < WINDOW_GAP_M {
                out.push(Finding::error(
                    "window-spacing",
                    format!("{} and {}", windows[a].0, windows[b].0),
                    best.1,
                    format!("the real windows {} and {} come within {:.0} m of each other; each needs {:.0} m to blend out", windows[a].0, windows[b].0, best.0, WINDOW_GAP_M),
                    format!("move one window (rotate and offset its import) so at least {:.0} m of invented land or water lies between them", WINDOW_GAP_M),
                ));
            }
        }
    }
    out
}

/// A road is gravel when gravel sectors cover most of it.
pub fn is_gravel(r: &world::design::RoadPlan) -> bool {
    r.sectors.iter().filter(|s| s.surface == "gravel").map(|s| (s.to - s.from).abs()).sum::<f64>() >= 0.5
}

pub fn gravel(map: &Map) -> Vec<Finding> {
    let d = &map.design;
    let degree = |id: &str| d.roads.iter().filter(|r| r.from == id || r.to == id).count();
    let mut out = Vec::new();
    for r in d.roads.iter().filter(|r| is_gravel(r)) {
        for end in [&r.from, &r.to] {
            if degree(end) == 1 {
                let j = d.junctions.iter().find(|j| &j.id == end);
                out.push(Finding::error(
                    "gravel",
                    &r.name,
                    j.map_or((0.0, 0.0), |j| (j.x, j.y)),
                    format!("{} ends at {} with nowhere to go: a gravel dead end", r.name, j.map_or(end.as_str(), |j| j.name.as_str())),
                    format!("carry {} on to another road or track so it makes a loop", r.name),
                ));
            }
        }
        let line = road_line(map, r);
        for j in d.junctions.iter().filter(|j| j.id != r.from && j.id != r.to) {
            let gap = distance_to_line(&line, (j.x, j.y)) * 1000.0;
            if gap < GRAVEL_CLEAR_M {
                out.push(Finding::error(
                    "gravel",
                    &r.name,
                    (j.x, j.y),
                    format!("{} passes {:.0} m from {}, a junction it doesn't use", r.name, gap, j.name),
                    format!("end {} at {} or route it at least {:.0} m clear", r.name, j.name, GRAVEL_CLEAR_M),
                ));
            }
        }
    }
    out
}
