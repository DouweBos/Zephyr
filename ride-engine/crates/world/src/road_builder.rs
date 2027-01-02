//! Builds Aeolia's junctions and roads from its design: each road's line from its drawn corners, then its heights
//! (ZephyrKit `RoadBuilder`).

use crate::design::{AeoliaDesign, Grade};
use crate::land::{AeoliaLand, Water};
use crate::road::{sample, Junction, Road, RoadClass};
use crate::route::{smooth, SPACING};
use crate::shapes::{crossing, p};
use crate::surface::{stretches, Centres};
use crate::swift::{smax, smin};
use std::collections::HashMap;

pub type Pt = (f64, f64);

pub const MAX_GRADE: f64 = 0.10;
pub const SMOOTHING: i64 = 20;
pub const REACH_M: f64 = 32.0;
pub const RIVER_CLEARANCE: f64 = 3.0;
pub const CANAL_CLEARANCE: f64 = 1.8;

/// `stride(from:through:by:)` over Doubles, each value computed from the start as Swift does.
pub fn stride_through(start: f64, end: f64, step: f64) -> Vec<f64> {
    let mut out = vec![];
    let mut k = 0.0;
    loop {
        let v = start + step * k;
        if if step > 0.0 { v >= end } else { v <= end } {
            if v == end {
                out.push(v);
            }
            return out;
        }
        out.push(v);
        k += 1.0;
    }
}

/// `stride(from:to:by:)` over Doubles.
pub fn stride_to(start: f64, end: f64, step: f64) -> Vec<f64> {
    let mut out = vec![];
    let mut k = 0.0;
    loop {
        let v = start + step * k;
        if if step > 0.0 { v >= end } else { v <= end } {
            return out;
        }
        out.push(v);
        k += 1.0;
    }
}

pub fn junctions(design: &AeoliaDesign, land: &AeoliaLand) -> Vec<Junction> {
    design
        .junctions
        .iter()
        .map(|j| {
            let (x, y) = (j.x * 1000.0, j.y * 1000.0);
            if let Some(e) = j.elevation {
                return Junction { id: j.id.clone(), name: j.name.clone(), x, y, elevation_m: e };
            }
            // A junction sits on the average ground around it, so every road meeting there arrives at one height.
            let (mut sum, mut count) = (0.0, 0.0);
            for dx in stride_through(-150.0, 150.0, 50.0) {
                for dy in stride_through(-150.0, 150.0, 50.0) {
                    sum += land.height(x + dx, y + dy);
                    count += 1.0;
                }
            }
            Junction { id: j.id.clone(), name: j.name.clone(), x, y, elevation_m: smax(3.0, sum / count) }
        })
        .collect()
}

#[derive(Clone, Copy, Debug)]
pub struct Corner {
    pub x: f64,
    pub y: f64,
    pub radius: f64,
    pub pin: Option<f64>,
}

fn nearest_index(line: &[Pt], q: Pt) -> usize {
    let mut best = 0;
    for i in 1..line.len() {
        if (line[i].0 - q.0).hypot(line[i].1 - q.1) < (line[best].0 - q.0).hypot(line[best].1 - q.1) {
            best = i;
        }
    }
    best
}

pub fn roads(junctions: &[Junction], design: &AeoliaDesign, land: &AeoliaLand, centres: &Centres) -> Vec<Road> {
    let mut by_id: HashMap<&str, &Junction> = HashMap::new();
    for j in junctions {
        by_id.entry(j.id.as_str()).or_insert(j);
    }
    let mut out = vec![];
    for (index, plan) in design.roads.iter().enumerate() {
        let (Some(a), Some(b)) = (by_id.get(plan.from.as_str()), by_id.get(plan.to.as_str())) else { continue };
        let mut corners = vec![Corner { x: a.x, y: a.y, radius: 0.0, pin: None }];
        if let Some(follow) = &plan.follow {
            corners.extend(crate::road_follow::followed(follow, a, b, land).into_iter().map(|q| Corner { x: q.0, y: q.1, radius: plan.radius, pin: None }));
        } else {
            corners.extend(plan.path.iter().map(|q| Corner {
                x: q[0] * 1000.0,
                y: q[1] * 1000.0,
                radius: if q.len() > 2 && q[2] > 0.0 { q[2] } else { plan.radius },
                pin: if q.len() > 3 && q[3] > 0.0 { Some(q[3]) } else { None },
            }));
        }
        corners.push(Corner { x: b.x, y: b.y, radius: 0.0, pin: None });
        let (aligned, points) = crate::road_alignment::align(&corners);
        let wiggled = if plan.wiggle > 0.0 { crate::road_alignment::wiggle(&aligned, plan.wiggle, index as i64) } else { aligned };
        let line = resample(&wiggled, SPACING);
        let mut pins = vec![(0usize, a.elevation_m)];
        for (k, corner) in corners.iter().enumerate() {
            if let Some(pin) = corner.pin {
                pins.push((nearest_index(&line, points[k]), pin));
            }
        }
        for j in plan.crossings.iter().filter_map(|id| by_id.get(id.as_str())) {
            pins.push((nearest_index(&line, (j.x, j.y)), j.elevation_m));
        }
        pins.push((line.len() - 1, b.elevation_m));
        // Tunnels in samples: inside them the road doesn't follow the ground over it, and no river deep under the
        // hill lifts it (one at a portal stays, for validation to name).
        let last = (line.len() - 1) as f64;
        let spans: Vec<(usize, usize)> = plan
            .tunnels
            .iter()
            .map(|t| ((t.from.clamp(0.0, 1.0) * last).round() as usize, (t.to.clamp(0.0, 1.0) * last).round() as usize))
            .filter(|(a, b)| b > a)
            .collect();
        let under = |m: f64| {
            let zone = crate::tunnel::PORTAL_ZONE_M;
            spans.iter().any(|&(a, b)| m >= a as f64 * SPACING + zone && m <= b as f64 * SPACING - zone)
        };
        let crossings: Vec<((f64, f64), f64, String)> = if plan.deck.is_some() {
            vec![]
        } else {
            bridges_named(&line, &land.waters, &plan.bridges).into_iter().filter(|c| !(under(c.0 .0) && under(c.0 .1))).collect()
        };
        let mut heights = if plan.deck.is_some() {
            // A deck spans the sea at an even grade between its ends; no corner pins it.
            crate::road_alignment::steady_profile(&line, &[pins[0], pins[pins.len() - 1]])
        } else if plan.grade == Grade::Steady {
            crate::road_alignment::steady_profile(&line, &pins)
        } else {
            crate::road_alignment::profile_through(&line, &pins, plan.lift, plan.max_grade, plan.smoothing, land, &spans)
        };
        // A ford takes the road down through the water; a bridge lifts it clear.
        let (fords, crossings): (Vec<_>, Vec<_>) = crossings.into_iter().partition(|c| c.2 == FORD);
        let clearances: Vec<((f64, f64), f64)> = crossings.iter().map(|c| (c.0, c.1)).collect();
        heights = clear(&heights, &clearances);
        for f in &fords {
            heights = clear(&ford(&heights, f.0, f.1), &[(f.0, f.1 - FORD_DEPTH_M)]);
        }
        let samples = line.iter().zip(&heights).map(|(q, &h)| sample(q.0, q.1, h)).collect();
        let mut road = Road::new(index, plan.name.clone(), plan.from.clone(), plan.to.clone(), samples);
        road.road_class = plan.road_class;
        road.half_width = plan.road_class.half_width();
        road.reach_m = plan.reach.unwrap_or(if plan.road_class == RoadClass::Boulevard { REACH_M } else { REACH_M * 0.8 });
        road.bridges = if plan.deck.is_some() { deck_span(&line, land, road.length_m()) } else { crossings.iter().map(|c| c.0).collect() };
        if crossings.iter().any(|c| c.2 != "stone") {
            road.bridge_kinds = crossings.iter().map(|c| c.2.clone()).collect();
        }
        road.fords = fords.iter().map(|f| f.0).collect();
        road.surfaces = stretches(&road, plan, centres);
        road.tunnels = spans
            .iter()
            .zip(plan.tunnels.iter().filter(|t| (t.to.clamp(0.0, 1.0) * last).round() > (t.from.clamp(0.0, 1.0) * last).round()))
            .map(|(&(a, b), t)| crate::tunnel::Tunnel { start_m: a as f64 * SPACING, end_m: b as f64 * SPACING, style: t.style, name: t.name.clone() })
            .collect();
        out.push(road);
    }
    out
}

/// A deck's bridge: from where it leaves the land to where it reaches land again, so it meets its junctions as a road.
fn deck_span(line: &[Pt], land: &AeoliaLand, length: f64) -> Vec<(f64, f64)> {
    let sea: Vec<usize> = (0..line.len()).filter(|&i| land.height(line[i].0, line[i].1) < 0.5).collect();
    match (sea.first(), sea.last()) {
        (Some(&a), Some(&b)) => vec![(smax(0.0, a as f64 * SPACING - SPACING), smin(length, b as f64 * SPACING + SPACING))],
        _ => vec![],
    }
}

pub const FORD: &str = "ford";
/// How far under the water's level a ford's road runs, metres: a wash a few centimetres deep over its stones.
pub const FORD_DEPTH_M: f64 = 0.06;

/// The road brought down through a ford over `span` at `level`, easing back to its own line over about 60 m.
pub fn ford(heights: &[f64], span: (f64, f64), level: f64) -> Vec<f64> {
    let (lo, hi) = span;
    let target = level - FORD_DEPTH_M;
    let cut: Vec<f64> = (0..heights.len())
        .map(|i| {
            let m = i as f64 * SPACING;
            let d = if m < lo { lo - m } else if m > hi { m - hi } else { 0.0 };
            smax(0.0, heights[i] - (target + d * 0.06))
        })
        .collect();
    if !cut.iter().any(|&c| c > 0.0) {
        return heights.to_vec();
    }
    let dip = smooth(&cut, 3, false);
    let scale = (0..heights.len()).map(|i| if dip[i] > 1e-6 { cut[i] / dip[i] } else { 0.0 }).reduce(smax).unwrap_or(1.0);
    (0..heights.len()).map(|i| heights[i] - dip[i] * smax(1.0, scale)).collect()
}

/// `bridges`, each with its kind, at the clearance and of the kind the road's design names for that water.
pub fn bridges_named(line: &[Pt], waters: &[Water], named: &[crate::river::RoadBridge]) -> Vec<((f64, f64), f64, String)> {
    let mut out = vec![];
    for water in waters {
        let plan = named.iter().find(|b| b.water == water.name);
        for (span, level) in bridges(line, std::slice::from_ref(water)) {
            match plan {
                Some(b) => {
                    let (segment, t) = nearest_on(water, line, span);
                    // A ford meets the water itself; a bridge clears it.
                    let clear = if b.kind == FORD { water.level_at(segment, t) } else { b.clearance.map_or(level, |c| water.level_at(segment, t) + c) };
                    out.push((span, clear, b.kind.clone()));
                }
                None => out.push((span, level, "stone".to_owned())),
            }
        }
    }
    out
}

/// Where on the water a bridge's middle crosses it.
fn nearest_on(water: &Water, line: &[Pt], span: (f64, f64)) -> (usize, f64) {
    let i = (((span.0 + span.1) / 2.0 / SPACING).round() as usize).min(line.len() - 1);
    let (_, segment, t) = water.line.nearest(line[i].0, line[i].1);
    (segment, t)
}

/// Every stretch of water the line crosses, and the height its bridge must clear.
pub fn bridges(line: &[Pt], waters: &[Water]) -> Vec<((f64, f64), f64)> {
    let mut out = vec![];
    for water in waters {
        let points = &water.line.points;
        for i in 0..line.len().saturating_sub(1) {
            let (a, b) = (p(line[i].0, line[i].1), p(line[i + 1].0, line[i + 1].1));
            for k in 0..points.len().saturating_sub(1) {
                let Some((t, u)) = crossing(a, b, points[k], points[k + 1]) else { continue };
                let width = water.width(k, u);
                if width <= 0.0 {
                    continue;
                }
                let (pp, q) = (points[k], points[k + 1]);
                let cross = ((b.x - a.x) * (q.y - pp.y) - (b.y - a.y) * (q.x - pp.x)).abs()
                    / smax(1e-6, (b.x - a.x).hypot(b.y - a.y) * (q.x - pp.x).hypot(q.y - pp.y));
                let at = (i as f64 + t) * SPACING;
                let half = width / 2.0 / smax(0.35, cross) + 10.0;
                let level = water.level_at(k, u) + if water.canal || width < 8.0 { CANAL_CLEARANCE } else { RIVER_CLEARANCE };
                out.push(((smax(0.0, at - half), at + half), level));
            }
        }
    }
    out
}

/// Raises the road over each bridge to clear its water, easing it up and down over the approaches.
pub fn clear(heights: &[f64], crossings: &[((f64, f64), f64)]) -> Vec<f64> {
    let mut h = heights.to_vec();
    for &((lo, hi), clear) in crossings {
        let need: Vec<f64> = (0..h.len())
            .map(|i| {
                let m = i as f64 * SPACING;
                let d = if m < lo { lo - m } else if m > hi { m - hi } else { 0.0 };
                smax(0.0, clear - d * 0.03 - h[i])
            })
            .collect();
        if !need.iter().any(|&n| n > 0.0) {
            continue;
        }
        let hump = smooth(&need, 6, false);
        let scale = (0..h.len()).map(|i| if hump[i] > 1e-6 { need[i] / hump[i] } else { 0.0 }).reduce(smax).unwrap_or(1.0);
        for i in 0..h.len() {
            h[i] += hump[i] * smax(1.0, scale);
        }
    }
    h
}

/// Centripetal Catmull-Rom through the control points, densely sampled: smooth bends with no overshoot.
pub fn spline(points: &[Pt]) -> Vec<Pt> {
    if points.len() < 2 {
        return points.to_vec();
    }
    let (first, second) = (points[0], points[1]);
    let (last, before) = (points[points.len() - 1], points[points.len() - 2]);
    let mut padded = vec![(2.0 * first.0 - second.0, 2.0 * first.1 - second.1)];
    padded.extend_from_slice(points);
    padded.push((2.0 * last.0 - before.0, 2.0 * last.1 - before.1));
    let mut out = vec![];
    let knot = |t: f64, a: Pt, b: Pt| t + smax(1e-3, ((b.0 - a.0) * (b.0 - a.0) + (b.1 - a.1) * (b.1 - a.1)).powf(0.25));
    for i in 1..(padded.len() - 2) {
        let (p0, p1, p2, p3) = (padded[i - 1], padded[i], padded[i + 1], padded[i + 2]);
        let t0 = 0.0;
        let t1 = knot(t0, p0, p1);
        let t2 = knot(t1, p1, p2);
        let t3 = knot(t2, p2, p3);
        let steps = 8.max(((p2.0 - p1.0).hypot(p2.1 - p1.1) / 4.0) as i64);
        for s in 0..steps {
            let t = t1 + (t2 - t1) * s as f64 / steps as f64;
            let lerp = |a: Pt, b: Pt, ta: f64, tb: f64| {
                let w = (t - ta) / (tb - ta);
                (a.0 + (b.0 - a.0) * w, a.1 + (b.1 - a.1) * w)
            };
            let (a1, a2, a3) = (lerp(p0, p1, t0, t1), lerp(p1, p2, t1, t2), lerp(p2, p3, t2, t3));
            let (b1, b2) = (lerp(a1, a2, t0, t2), lerp(a2, a3, t1, t3));
            out.push(lerp(b1, b2, t1, t2));
        }
    }
    out.push(last);
    out
}

/// Evenly spaced points along a polyline, as close to `spacing` apart as divides its length, ending at its end.
pub fn resample(line: &[Pt], spacing: f64) -> Vec<Pt> {
    let lengths: Vec<f64> = line.windows(2).map(|w| (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1)).collect();
    let total = lengths.iter().fold(0.0, |a, b| a + b);
    let count = ((total / spacing).round() as i64).max(1) as usize;
    let step = total / count as f64;
    let mut out = vec![];
    let (mut segment, mut walked) = (0usize, 0.0);
    for k in 0..count {
        let target = k as f64 * step;
        while segment + 1 < lengths.len() && walked + lengths[segment] < target {
            walked += lengths[segment];
            segment += 1;
        }
        let w = if lengths[segment] > 0.0 { (target - walked) / lengths[segment] } else { 0.0 };
        let (a, b) = (line[segment], line[segment + 1]);
        out.push((a.0 + (b.0 - a.0) * w, a.1 + (b.1 - a.1) * w));
    }
    if let Some(&end) = line.last() {
        out.push(end);
    }
    out
}

/// An even grade from one junction to the next, easing in and out over the first and last few hundred metres.
pub fn steady_between(line: &[Pt], start: f64, end: f64) -> Vec<f64> {
    let n = line.len();
    let ease = smin(0.15, 300.0 / (n as f64 * SPACING));
    (0..n)
        .map(|i| {
            let t = i as f64 / (n.max(2) - 1) as f64;
            let shaped = if t < ease {
                t * t / (2.0 * ease)
            } else if t > 1.0 - ease {
                1.0 - ease - (1.0 - t) * (1.0 - t) / (2.0 * ease)
            } else {
                t - ease / 2.0
            };
            start + (end - start) * shaped / (1.0 - ease)
        })
        .collect()
}
