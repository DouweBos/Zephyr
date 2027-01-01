//! A ride along the island's roads, a point every `SPACING` metres (ZephyrKit `Route`, `SteadySections`).

use crate::road::{RoadSample, Traversal};
use crate::segments::RouteSegment;
use crate::surface::SurfaceStretch;
use crate::swift::{remainder, smax, smin};
use serde::{Deserialize, Serialize};

pub const SPACING: f64 = 10.0;
/// The track's step: a rider's metres along it are metres on the ground round a tight bend too.
pub const TRACK_STEP: f64 = 1.0;
/// A climb averages at least this (`RouteWorkout.climbGrade`).
pub const CLIMB_GRADE: f64 = 0.03;
pub const STEADY_MIN_M: f64 = 1000.0;
pub const STEADY_BAND: f64 = 0.03;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Default)]
pub enum RouteStyle {
    #[default]
    Flats,
    Coast,
    Hills,
    Alpine,
    Classic,
}

impl RouteStyle {
    pub fn name(self) -> &'static str {
        ["flats", "coast", "hills", "alpine", "classic"][self as usize]
    }

    /// The style a name stands for.
    pub fn named(name: &str) -> Option<RouteStyle> {
        use RouteStyle::*;
        [Flats, Coast, Hills, Alpine, Classic].into_iter().find(|s| s.name() == name)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Climb {
    pub start_m: f64,
    pub length_m: f64,
    pub average_grade: f64,
    pub max_grade: f64,
}

impl Climb {
    pub fn end_m(&self) -> f64 {
        self.start_m + self.length_m
    }

    pub fn gain_m(&self) -> f64 {
        self.length_m * self.average_grade
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoutePoint {
    pub distance_m: f64,
    pub x: f64,
    pub y: f64,
    pub elevation_m: f64,
    /// Rise over run to the next point.
    pub grade: f64,
    pub heading: f64,
}

/// An interpolated place on a route.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RoutePosition {
    pub x: f64,
    pub y: f64,
    pub elevation_m: f64,
    pub heading: f64,
}

#[derive(Clone, Debug, PartialEq, Default)]
pub struct Route {
    pub id: String,
    pub name: String,
    pub style: RouteStyle,
    pub is_loop: bool,
    pub points: Vec<RoutePoint>,
    pub climbs: Vec<Climb>,
    pub steady_sections: Vec<Climb>,
    pub traversals: Vec<Traversal>,
    pub surfaces: Vec<SurfaceStretch>,
    pub segments: Vec<RouteSegment>,
    pub junctions_m: Vec<f64>,
    /// Where the route turns back down the road it came, in route metres (a climb's top, an out-and-back's end).
    pub turnarounds_m: Vec<f64>,
    /// The line every `TRACK_STEP` metres; empty for a route made from points alone, which then runs on its chords.
    pub track: Vec<[f32; 2]>,
    /// How far a rider's centre may sit right and left of the line every `ROOM_SPACING` metres and stay on the tarmac.
    pub room_right: Vec<f32>,
    pub room_left: Vec<f32>,
    /// Where each of Summit Isle's gates starts, route metres: the next `SPACING` metres are the gate, level, the
    /// first half at the near gate and the second at the far one (spec/composites/climb-islands.md).
    pub portals_m: Vec<f64>,
    /// Where the route runs through a tunnel, route metres (spec/composites/tunnels.md).
    pub tunnels: Vec<crate::tunnel::Tunnel>,
}

impl Route {
    /// A route through these road samples, resampled every `SPACING` metres. A loop's last sample meets its first.
    pub fn new(id: &str, name: &str, style: RouteStyle, samples: &[RoadSample], is_loop: bool) -> Self {
        let mut line = if is_loop { resample_evenly(samples) } else { resample(samples) };
        if is_loop && line.len() > 1 {
            line.pop();
        }
        let n = line.len();
        let points: Vec<RoutePoint> = (0..n)
            .map(|i| {
                let a = line[i];
                let next = if is_loop { Some(line[(i + 1) % n]) } else { line.get(i + 1).copied() };
                let heading = match next {
                    Some(b) => (b.y - a.y).atan2(b.x - a.x),
                    None => {
                        let q = line[i.saturating_sub(1)];
                        (a.y - q.y).atan2(a.x - q.x)
                    }
                };
                RoutePoint {
                    distance_m: i as f64 * SPACING,
                    x: a.x,
                    y: a.y,
                    elevation_m: a.elevation_m,
                    grade: (next.unwrap_or(a).elevation_m - a.elevation_m) / SPACING,
                    heading,
                }
            })
            .collect();
        let mut route = Self::from_points(id, name, style, points, is_loop);
        let mut dense = if is_loop { resample_evenly_split(samples, (SPACING / TRACK_STEP) as usize) } else { resample_step(samples, TRACK_STEP) };
        if is_loop && dense.len() > 1 {
            dense.pop();
        }
        route.track = dense.iter().map(|s| [s.x as f32, s.y as f32]).collect();
        route
    }

    /// A route through pieces of road joined by gates, each piece spread evenly so it ends on its last sample, each gate
    /// a level `SPACING` metres between one piece's end and the next one's start; a loop closes on its first point, or
    /// through one more gate when `wraps_through_gate`.
    pub fn through_gates(id: &str, name: &str, style: RouteStyle, pieces: &[Vec<RoadSample>], is_loop: bool, wraps_through_gate: bool) -> Self {
        let split = (SPACING / TRACK_STEP) as usize;
        let (mut line, mut dense, mut gates): (Vec<RoadSample>, Vec<RoadSample>, Vec<usize>) = (vec![], vec![], vec![]);
        // Each piece's heading where it meets a gate, as the gate stands (`meshes::place::portals`): its road's tangent
        // over the first or last two samples, not the chord to the next point, so a window through the gate and the
        // riders carried through it agree with the arches.
        let (mut tangent, mut ends): (Vec<(usize, f64)>, Vec<(usize, f64)>) = (vec![], vec![]);
        let along = |p: RoadSample, q: RoadSample| (q.y - p.y).atan2(q.x - p.x);
        let hold = |dense: &mut Vec<RoadSample>, a: RoadSample, b: RoadSample| {
            for j in 1..split {
                dense.push(if j < split / 2 { a } else { b });
            }
        };
        for piece in pieces.iter().filter(|p| p.len() > 1) {
            let points = resample_evenly_split(piece, 1);
            let track = resample_evenly_split(piece, split);
            if let (Some(&a), false) = (dense.last(), line.is_empty()) {
                gates.push(line.len() - 1);
                hold(&mut dense, a, track[0]);
                tangent.push((line.len(), along(piece[0], piece[2.min(piece.len() - 1)])));
            }
            line.extend(points);
            dense.extend(track);
            ends.push((line.len() - 1, along(piece[piece.len().saturating_sub(3)], piece[piece.len() - 1])));
        }
        if is_loop && line.len() > 1 {
            if wraps_through_gate {
                gates.push(line.len() - 1);
                if let Some(first) = pieces.iter().find(|p| p.len() > 1) {
                    tangent.push((0, along(first[0], first[2.min(first.len() - 1)])));
                }
                let last = dense[dense.len() - 1];
                hold(&mut dense, last, line[0]);
            } else {
                line.pop();
                dense.pop();
            }
        }
        let n = line.len();
        let points: Vec<RoutePoint> = (0..n)
            .map(|i| {
                let a = line[i];
                let gate = gates.contains(&i);
                let next = if is_loop { Some(line[(i + 1) % n]) } else { line.get(i + 1).copied() };
                let arch = |list: &[(usize, f64)]| list.iter().find(|&&(k, _)| k == i).map(|&(_, h)| h);
                let heading = match (next, arch(&tangent), arch(&ends).filter(|_| gate)) {
                    (_, Some(h), _) | (_, _, Some(h)) => h,
                    (Some(b), _, _) if !gate => (b.y - a.y).atan2(b.x - a.x),
                    _ => {
                        let q = line[if i == 0 { 0 } else { i - 1 }];
                        (a.y - q.y).atan2(a.x - q.x)
                    }
                };
                let grade = if gate { 0.0 } else { (next.unwrap_or(a).elevation_m - a.elevation_m) / SPACING };
                RoutePoint { distance_m: i as f64 * SPACING, x: a.x, y: a.y, elevation_m: a.elevation_m, grade, heading }
            })
            .collect();
        let mut route = Self::from_points(id, name, style, points, is_loop);
        route.track = dense.iter().map(|s| [s.x as f32, s.y as f32]).collect();
        route.portals_m = gates.iter().map(|&i| i as f64 * SPACING).collect();
        route
    }

    /// The gate a distance (wrapped) is in, by where it starts.
    pub fn gate_at(&self, distance_m: f64) -> Option<f64> {
        let d = self.wrap(distance_m);
        self.portals_m.iter().copied().find(|&p| d >= p && d < p + SPACING)
    }

    /// The first gate starting after `from` and before `to` (route metres, `to` past a loop's end allowed), in the
    /// same metres as `from`.
    pub fn gate_between(&self, from: f64, to: f64) -> Option<f64> {
        if self.portals_m.is_empty() || to <= from {
            return None;
        }
        let length = self.length_m();
        let lap = if self.is_loop && length > 0.0 { (from / length).floor() * length } else { 0.0 };
        let mut best: Option<f64> = None;
        for k in 0..3 {
            for &p in &self.portals_m {
                let at = lap + p + k as f64 * length;
                if at > from && at < to && best.is_none_or(|b| at < b) {
                    best = Some(at);
                }
                if !self.is_loop {
                    break;
                }
            }
            if !self.is_loop {
                break;
            }
        }
        best
    }

    /// Where the road is `distance_m` along as seen from `from_m`: on `from_m`'s side of any gate between them, the
    /// road carried straight on past its end, so nothing looks through a gate to the far island.
    pub fn position_toward(&self, from_m: f64, distance_m: f64) -> RoutePosition {
        let (lo, hi) = if distance_m >= from_m { (from_m, distance_m) } else { (distance_m, from_m) };
        let Some(gate) = self.gate_between(lo - SPACING, hi) else { return self.position(distance_m) };
        let middle = gate + SPACING / 2.0;
        let along = |base: RoutePosition, m: f64| RoutePosition {
            x: base.x + base.heading.cos() * m,
            y: base.y + base.heading.sin() * m,
            elevation_m: base.elevation_m,
            heading: base.heading,
        };
        match (from_m < middle, distance_m < middle) {
            (true, false) => along(self.position(gate), distance_m - gate),
            (false, true) => along(self.position(gate + SPACING), distance_m - gate - SPACING),
            _ => self.position(distance_m),
        }
    }

    /// A route from points already every `SPACING` metres; climbs and steady stretches are found from them.
    pub fn from_points(id: &str, name: &str, style: RouteStyle, points: Vec<RoutePoint>, is_loop: bool) -> Self {
        let climbs = climbs(&points, is_loop);
        let steady_sections = steady_sections(&points, &climbs, is_loop);
        Self { id: id.into(), name: name.into(), style, is_loop, points, climbs, steady_sections, ..Default::default() }
    }

    /// The tunnel at `distance_m` (wrapped onto a loop), if any.
    pub fn tunnel_at(&self, distance_m: f64) -> Option<&crate::tunnel::Tunnel> {
        let d = self.wrap(distance_m);
        self.tunnels.iter().find(|t| t.contains(d))
    }

    pub fn length_m(&self) -> f64 {
        (if self.is_loop { self.points.len() } else { self.points.len() - 1 }) as f64 * SPACING
    }

    pub fn gain_m(&self) -> f64 {
        self.points.windows(2).fold(0.0, |s, w| if self.portals_m.contains(&w[0].distance_m) { s } else { s + smax(0.0, w[1].elevation_m - w[0].elevation_m) })
    }

    /// Distance on the route: wrapped onto a loop for laps, held to the ends of an open route.
    pub fn wrap(&self, d: f64) -> f64 {
        let length = self.length_m();
        if !self.is_loop {
            return smin(length, smax(0.0, d));
        }
        (d % length + length) % length
    }

    /// Position, height and heading along the route's track, its line every metre along the curve the road is drawn
    /// on, so the rider glides round a bend on the road rather than across its chord, at an even pace.
    pub fn position(&self, distance_m: f64) -> RoutePosition {
        let d = self.wrap(distance_m);
        if let Some(gate) = self.gate_at(d) {
            // Through a gate: straight on through the near arch for its first half, then on towards the far one, over
            // the stone threshold each arch stands on, so nobody stops or leaves the paving.
            let i = (gate / SPACING).round() as usize;
            let (a, b) = (self.points[i], self.points[self.node(i as i64 + 1, self.points.len())]);
            let (base, m) = if d - gate < SPACING / 2.0 { (a, d - gate) } else { (b, d - gate - SPACING) };
            return RoutePosition {
                x: base.x + base.heading.cos() * m,
                y: base.y + base.heading.sin() * m,
                elevation_m: base.elevation_m,
                heading: base.heading,
            };
        }
        let u = d / SPACING;
        let n = self.points.len();
        let i = (n - 1).min(u as usize);
        let f = u - i as f64;
        let a = self.points[i];
        let b = self.points[self.node(i as i64 + 1, n)];
        let elevation = a.elevation_m + (b.elevation_m - a.elevation_m) * f;
        if self.track.len() <= 2 {
            let turn = remainder(b.heading - a.heading, 2.0 * std::f64::consts::PI);
            return RoutePosition { x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f, elevation_m: elevation, heading: a.heading + turn * f };
        }
        let v = d / TRACK_STEP;
        let m = self.track.len();
        let j = (m - 1).min(v as usize);
        let t = v - j as f64;
        let (p, q) = (self.track[j], self.track[self.node(j as i64 + 1, m)]);
        let (here, next) = (self.track_heading(j as i64), self.track_heading(j as i64 + 1));
        RoutePosition {
            x: (p[0] + (q[0] - p[0]) * t as f32) as f64,
            y: (p[1] + (q[1] - p[1]) * t as f32) as f64,
            elevation_m: elevation,
            heading: here + remainder(next - here, 2.0 * std::f64::consts::PI) * t,
        }
    }

    fn node(&self, i: i64, count: usize) -> usize {
        let c = count as i64;
        (if self.is_loop { (i % c + c) % c } else { (c - 1).min(i.max(0)) }) as usize
    }

    /// The track's direction at node `j`, across the nodes either side.
    fn track_heading(&self, j: i64) -> f64 {
        let m = self.track.len();
        let (a, b) = (self.track[self.node(j - 1, m)], self.track[self.node(j + 1, m)]);
        let (dx, dy) = ((b[0] - a[0]) as f64, (b[1] - a[1]) as f64);
        if dx.abs() + dy.abs() > 1e-4 {
            return dy.atan2(dx);
        }
        let c = self.track[self.node(j, m)];
        ((b[1] - c[1]) as f64).atan2((b[0] - c[0]) as f64)
    }
}

pub fn resample(samples: &[RoadSample]) -> Vec<RoadSample> {
    resample_step(samples, SPACING)
}

pub fn resample_step(samples: &[RoadSample], spacing: f64) -> Vec<RoadSample> {
    let Some(&first) = samples.first() else { return vec![] };
    let mut previous = first;
    let mut out = vec![previous];
    let mut carried = 0.0;
    for &sample in &samples[1..] {
        let mut segment = (sample.x - previous.x).hypot(sample.y - previous.y);
        while carried + segment >= spacing && segment > 0.0 {
            let w = (spacing - carried) / segment;
            previous = RoadSample {
                x: previous.x + (sample.x - previous.x) * w,
                y: previous.y + (sample.y - previous.y) * w,
                elevation_m: previous.elevation_m + (sample.elevation_m - previous.elevation_m) * w,
            };
            out.push(previous);
            segment = (sample.x - previous.x).hypot(sample.y - previous.y);
            carried = 0.0;
        }
        carried += segment;
        previous = sample;
    }
    out
}

/// A loop's points spread evenly round it, the last on the first, so it closes without a short step.
pub fn resample_evenly(samples: &[RoadSample]) -> Vec<RoadSample> {
    resample_evenly_split(samples, 1)
}

/// `split` points between each of the 10 m ones, for the track.
pub fn resample_evenly_split(samples: &[RoadSample], split: usize) -> Vec<RoadSample> {
    let lengths: Vec<f64> = samples.windows(2).map(|w| (w[1].x - w[0].x).hypot(w[1].y - w[0].y)).collect();
    let total: f64 = lengths.iter().fold(0.0, |a, b| a + b);
    let count = ((total / SPACING).round() as i64).max(1) as usize * split;
    let mut out = vec![];
    let (mut segment, mut walked) = (0usize, 0.0);
    for k in 0..count {
        let target = k as f64 * total / count as f64;
        while segment + 1 < lengths.len() && walked + lengths[segment] < target {
            walked += lengths[segment];
            segment += 1;
        }
        let w = if lengths[segment] > 0.0 { (target - walked) / lengths[segment] } else { 0.0 };
        let (a, b) = (samples[segment], samples[segment + 1]);
        out.push(RoadSample { x: a.x + (b.x - a.x) * w, y: a.y + (b.y - a.y) * w, elevation_m: a.elevation_m + (b.elevation_m - a.elevation_m) * w });
    }
    if let Some(&last) = samples.last() {
        out.push(last);
    }
    out
}

/// A moving average over `radius` either side, wrapping round a loop or held at the ends.
pub fn smooth(values: &[f64], radius: i64, wrapping: bool) -> Vec<f64> {
    let n = values.len() as i64;
    (0..n)
        .map(|i| {
            let mut sum = 0.0;
            for j in (i - radius)..=(i + radius) {
                let k = if wrapping { ((j % n) + n) % n } else { (n - 1).min(j.max(0)) };
                sum += values[k as usize];
            }
            sum / (2 * radius + 1) as f64
        })
        .collect()
}

fn max_grade(points: &[RoutePoint]) -> f64 {
    points.iter().map(|p| p.grade).reduce(smax).unwrap_or(0.0)
}

/// Stretches averaging 3% or more over at least 400 m, merged across short flattenings.
pub fn climbs(points: &[RoutePoint], is_loop: bool) -> Vec<Climb> {
    let grades = smooth(&points.iter().map(|p| p.grade).collect::<Vec<_>>(), 10, is_loop);
    let mut climbs = vec![];
    let mut start: Option<usize> = None;
    for (i, &grade) in grades.iter().enumerate() {
        if grade >= CLIMB_GRADE && start.is_none() {
            start = Some(i);
        }
        if grade < CLIMB_GRADE * 0.6 || i == grades.len() - 1 {
            if let Some(s) = start {
                let length = (i - s) as f64 * SPACING;
                let gain = points[i].elevation_m - points[s].elevation_m;
                if length >= 400.0 && gain / length >= CLIMB_GRADE {
                    climbs.push(Climb { start_m: points[s].distance_m, length_m: length, average_grade: gain / length, max_grade: max_grade(&points[s..=i]) });
                }
                start = None;
            }
        }
    }
    climbs
}

/// Greedy windows inside each climb whose grade, smoothed over 200 m, stays within the band.
pub fn steady_sections(points: &[RoutePoint], climbs: &[Climb], is_loop: bool) -> Vec<Climb> {
    let grades = smooth(&points.iter().map(|p| p.grade).collect::<Vec<_>>(), 10, is_loop);
    let mut out = vec![];
    for climb in climbs {
        let first = (climb.start_m / SPACING) as usize;
        let last = (points.len() - 1).min((climb.end_m() / SPACING) as usize);
        let mut i = first;
        while i < last {
            if grades[i] < CLIMB_GRADE {
                i += 1;
                continue;
            }
            let (mut low, mut high, mut j) = (grades[i], grades[i], i);
            while j + 1 <= last {
                let g = grades[j + 1];
                if !(g >= CLIMB_GRADE && smax(high, g) - smin(low, g) <= STEADY_BAND) {
                    break;
                }
                low = smin(low, g);
                high = smax(high, g);
                j += 1;
            }
            let length = (j - i) as f64 * SPACING;
            if length >= STEADY_MIN_M {
                let gain = points[j].elevation_m - points[i].elevation_m;
                out.push(Climb { start_m: points[i].distance_m, length_m: length, average_grade: gain / length, max_grade: max_grade(&points[i..=j]) });
            }
            i = j + 1;
        }
    }
    out
}
