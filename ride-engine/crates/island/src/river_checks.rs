//! What's wrong with a design's rivers (spec/composites/island-editor.md, Rivers): water spilling over low land, levels
//! stepping or rising with nothing to hold them, roads in the water, rivers crossing or ending nowhere, bridges too low
//! for boats, structures off their line and lakes' outflows at the wrong level. The hydrology is checked on the rivers
//! that carry it (banks, flow or structures); the shipped plain channels predate it.
use crate::preview::Preview;
use crate::validation::Issue;
use world::land::{lake_distance, Water, SEA_LEVEL};
use world::route::SPACING;
use world::shapes::crossing;

/// A level may wander this much between points, metres, before something must hold it.
const LEVEL_TOLERANCE: f64 = 0.3;
/// Rowing boats pass under a fixed bridge this high over the water, metres.
const BOAT_CLEARANCE: f64 = 1.5;
/// Water spills where the land just past its waterline lies more than this under it, metres.
const SPILL: f64 = 0.3;
/// A road under a crest this many samples running counts as on the dyke, not ramping onto it.
const UNDER_RUN: usize = 5;
/// How far under a crest a road on it may sit, metres: the rounded top of its ramp.
const UNDER_CREST: f64 = 0.3;
/// Along its line the checks look every so many metres.
const STEP_M: f64 = 25.0;

fn error(code: &str, subject: &str, message: String) -> Issue {
    Issue { error: true, code: code.into(), subject: subject.into(), message }
}

fn warning(code: &str, subject: &str, message: String) -> Issue {
    Issue { error: false, code: code.into(), subject: subject.into(), message }
}

fn km(metres: f64) -> String {
    format!("{:.2}", metres / 1000.0)
}

/// A river the hydrology checks cover.
pub fn checked(w: &Water) -> bool {
    w.sectioned() || !w.extras.structures.is_empty()
}

/// Whether a point lies in water: the sea, a lake or another river's waterline.
fn wet(p: &Preview, x: f64, y: f64, except: &Water) -> bool {
    p.land.inland(x, y) < 0.0
        || lake_distance(&p.land.lakes, x, y, 30.0) < 5.0
        || p.land.waters.iter().any(|o| !std::ptr::eq(o, except) && !o.line.is_far(x, y, 80.0) && {
            let (d, s, t) = o.line.nearest(x, y);
            d < o.width(s, t) / 2.0 + 2.0
        })
}

/// Points every `STEP_M` along the line: where, and the segment and share there.
fn along(w: &Water) -> Vec<(f64, f64, usize, f64)> {
    let pts = &w.line.points;
    let mut out = vec![];
    for s in 0..pts.len().saturating_sub(1) {
        let length = (pts[s + 1].x - pts[s].x).hypot(pts[s + 1].y - pts[s].y);
        let n = (length / STEP_M).ceil().max(1.0) as usize;
        for k in 0..n {
            let t = (k as f64 + 0.5) / n as f64;
            out.push((pts[s].x + (pts[s + 1].x - pts[s].x) * t, pts[s].y + (pts[s + 1].y - pts[s].y) * t, s, t));
        }
    }
    out
}

/// Which end the water runs out of: the lower one, or the way its flow runs.
fn mouth_is_last(w: &Water) -> bool {
    if w.extras.flow != 0.0 {
        return w.extras.flow > 0.0;
    }
    w.levels.first().copied().unwrap_or(0.0) >= w.levels.last().copied().unwrap_or(0.0)
}

pub fn check(p: &Preview) -> Vec<Issue> {
    let mut out = vec![];
    for (index, w) in p.land.waters.iter().enumerate() {
        let plan = &p.design.rivers[index];
        let name = w.name.as_str();
        let n = w.levels.len();
        for (k, s) in plan.extras.structures.iter().enumerate() {
            if !(s.at >= 0.0 && s.at <= (n.max(1) - 1) as f64) {
                out.push(error("structure-off-line", name, format!("{name}'s structure {k} ({}) is at {}, past its line's {} points", s.name, s.at, n)));
            }
        }
        if !checked(w) {
            continue;
        }
        let held = |segment: usize| w.step_in(segment).is_some();
        let flat_water = w.canal || w.extras.banks.is_some();
        for i in 0..n.saturating_sub(1) {
            let rise = w.levels[i + 1] - w.levels[i];
            if flat_water && rise.abs() > LEVEL_TOLERANCE && !held(i) {
                out.push(error(
                    "level-step-without-structure",
                    name,
                    format!("{name}'s level changes {:.1} m between points {i} and {} with no lock, sluice or weir there", rise, i + 1),
                ));
            }
            let uphill = if mouth_is_last(w) { rise } else { -rise };
            if !w.canal && uphill > LEVEL_TOLERANCE && !held(i) {
                out.push(error("river-runs-uphill", name, format!("{name} rises {:.1} m downstream between points {i} and {}", uphill, i + 1)));
            }
        }
        let last = mouth_is_last(w);
        let mouth = if last { w.line.points[n - 1] } else { w.line.points[0] };
        for (k, q) in w.line.points.iter().enumerate() {
            let is_mouth = if last { k == n - 1 } else { k == 0 };
            if !is_mouth && p.land.inland(q.x, q.y) < 0.0 {
                out.push(error("river-off-land", name, format!("{name}'s point {k} at {}, {} km is out at sea", km(q.x), km(q.y))));
            }
        }
        let ends_in_water = p.land.inland(mouth.x, mouth.y) < 60.0
            || lake_distance(&p.land.lakes, mouth.x, mouth.y, 60.0) < 40.0
            || p.land.waters.iter().any(|o| !std::ptr::eq(o, w) && o.line.nearest(mouth.x, mouth.y).0 < o.widths.iter().fold(0.0, |m: f64, v| m.max(*v)) / 2.0 + 30.0);
        if !ends_in_water {
            out.push(warning("river-mouth-off-coast", name, format!("{name} ends at {}, {} km, neither at the sea, a lake nor another river", km(mouth.x), km(mouth.y))));
        }
        if let Some((x, y, level, drop)) = spill(p, w) {
            out.push(error("water-spills", name, format!("{name}'s water at {level:.1} m spills over land {drop:.1} m lower near {}, {} km", km(x), km(y))));
        }
    }
    out.extend(crossings(p));
    out.extend(roads(p));
    out.extend(outflows(p));
    out
}

/// The first place the land just outside a checked river's waterline lies under its water, away from its mouth and
/// other water.
fn spill(p: &Preview, w: &Water) -> Option<(f64, f64, f64, f64)> {
    for (x, y, segment, _) in along(w) {
        let a = w.across(x, y);
        let level = a.section.level;
        if level <= SEA_LEVEL + 0.3 {
            continue;
        }
        let (tx, ty) = w.tangent(segment);
        for side in [1.0, -1.0] {
            let d = a.section.half + 1.5;
            let (px, py) = (x - ty * side * d, y + tx * side * d);
            // Against the water nearest that point: at a bend or a steep run it may be another stretch's.
            let here = w.across(px, py);
            let level = here.section.level;
            if wet(p, px, py, w) || here.d < here.section.half {
                continue;
            }
            let g = p.ground(px, py);
            if g < level - SPILL {
                return Some((px, py, level, level - g));
            }
        }
    }
    None
}

/// Two waters, one of them checked, whose lines cross away from either's end.
fn crossings(p: &Preview) -> Vec<Issue> {
    let mut out = vec![];
    let ws = &p.land.waters;
    for i in 0..ws.len() {
        for j in (i + 1)..ws.len() {
            let (a, b) = (&ws[i], &ws[j]);
            if !(checked(a) || checked(b)) {
                continue;
            }
            let near_end = |w: &Water, x: f64, y: f64| {
                let (first, last) = (w.line.points[0], w.line.points[w.line.points.len() - 1]);
                let reach = w.widths.iter().fold(0.0, |m: f64, v| m.max(*v)) + 30.0;
                (first.x - x).hypot(first.y - y) < reach || (last.x - x).hypot(last.y - y) < reach
            };
            'pairs: for s in a.line.points.windows(2) {
                for t in b.line.points.windows(2) {
                    let Some((u, _)) = crossing(s[0], s[1], t[0], t[1]) else { continue };
                    let (x, y) = (s[0].x + (s[1].x - s[0].x) * u, s[0].y + (s[1].y - s[0].y) * u);
                    if near_end(a, x, y) || near_end(b, x, y) {
                        continue;
                    }
                    out.push(error(
                        "rivers-cross",
                        &format!("{} / {}", a.name, b.name),
                        format!("{} crosses {} near {}, {} km with no point they share", a.name, b.name, km(x), km(y)),
                    ));
                    break 'pairs;
                }
            }
        }
    }
    out
}

/// Roads in a checked river's water off their bridges, on a dyke below its crest, and fixed bridges too low for boats.
fn roads(p: &Preview) -> Vec<Issue> {
    let mut out = vec![];
    for road in &p.roads {
        let plan = &p.design.roads[road.id];
        for b in &plan.bridges {
            let low = b.clearance.is_some_and(|c| c < BOAT_CLEARANCE);
            if b.kind == "fixed" && low {
                out.push(warning(
                    "bridge-clearance",
                    &road.name,
                    format!("{}'s fixed bridge over {} clears it by {:.1} m, under the {BOAT_CLEARANCE} m boats need", road.name, b.water, b.clearance.unwrap_or(0.0)),
                ));
            }
        }
        let (mut in_water, mut under, mut run) = (None, None, 0);
        for (i, s) in road.samples.iter().enumerate() {
            let metres = i as f64 * SPACING;
            if road.is_bridge(metres) {
                continue;
            }
            for w in p.land.waters.iter().filter(|w| w.sectioned()) {
                if w.line.is_far(s.x, s.y, 80.0) {
                    continue;
                }
                let a = w.across(s.x, s.y);
                if in_water.is_none() && a.d < a.section.half + road.half_width - 0.5 {
                    in_water = Some((metres, w.name.clone()));
                }
            }
            // Along the crest, not ramping up across it: under it for `UNDER_RUN` samples running with the water.
            let along_crest = p.land.crest_at(s.x, s.y).filter(|crest| s.elevation_m < crest - UNDER_CREST && runs_with_water(p, road, i));
            match along_crest {
                Some(crest) if under.is_none() => {
                    run += 1;
                    if run == UNDER_RUN {
                        under = Some((metres, crest, s.elevation_m));
                    }
                }
                _ => run = 0,
            }
        }
        if let Some((m, water)) = in_water {
            out.push(error("road-in-water", &road.name, format!("{}'s edge runs into {water} {} m along, off any bridge", road.name, m.round())));
        }
        if let Some((m, crest, h)) = under {
            out.push(warning("bank-under-road", &road.name, format!("{} runs {:.1} m under the dyke's {:.1} m crest {} m along", road.name, crest - h, crest, m.round())));
        }
    }
    out
}

/// Whether a road's heading at a sample runs with the nearest banked water's line.
fn runs_with_water(p: &Preview, road: &world::road::Road, i: usize) -> bool {
    let s = &road.samples;
    let (a, b) = (s[i.saturating_sub(1)], s[(i + 1).min(s.len() - 1)]);
    let (dx, dy) = (b.x - a.x, b.y - a.y);
    let l = dx.hypot(dy);
    if l < 1e-6 {
        return false;
    }
    p.land.waters.iter().filter(|w| w.extras.banks.is_some() && !w.line.is_far(s[i].x, s[i].y, w.reach())).any(|w| {
        let (tx, ty) = w.tangent(w.across(s[i].x, s[i].y).segment);
        ((dx * tx + dy * ty) / l).abs() > 0.9
    })
}

/// Each lake's outflow exists and starts at the lake's level.
fn outflows(p: &Preview) -> Vec<Issue> {
    let mut out = vec![];
    for lake in &p.design.lakes {
        let Some(name) = &lake.outflow else { continue };
        match p.land.waters.iter().find(|w| &w.name == name) {
            None => out.push(error("outflow-level", &lake.name, format!("{} drains by {name}, which isn't a river", lake.name))),
            Some(w) => {
                let start = w.levels.first().copied().unwrap_or(lake.level);
                if (start - lake.level).abs() > LEVEL_TOLERANCE {
                    out.push(error(
                        "outflow-level",
                        &lake.name,
                        format!("{}'s outflow {name} starts at {start:.1} m, {:.1} m off the lake's {:.1} m", lake.name, start - lake.level, lake.level),
                    ));
                }
            }
        }
    }
    out
}
