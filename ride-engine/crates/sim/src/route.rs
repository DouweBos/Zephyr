//! A ride's road: a point every 10 m with its height and heading, plus the surfaces, segments and junctions along it
//! (ZephyrKit `Ride/Route.swift`). This is the sim's seam to the world: the world builds a `Route` from the island's
//! roads (`Route::new` from road samples, or `Route::from_points`), and the sim only reads it.

use crate::rng::remainder;
use crate::surface::{ClimbKilometre, ROAD_HALF_WIDTH, RoadSurface, RouteSegment, SegmentKind, SurfaceStretch, Traversal};
use serde::{Deserialize, Serialize};

/// Climbs average this grade or more (`RouteWorkout.climbGrade`).
pub const CLIMB_GRADE: f64 = 0.03;

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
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

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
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

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RoutePosition {
    pub x: f64,
    pub y: f64,
    pub elevation_m: f64,
    pub heading: f64,
}

/// A point along a road's centre line.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoadSample {
    pub x: f64,
    pub y: f64,
    pub elevation_m: f64,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct Route {
    pub id: String,
    pub name: String,
    pub is_loop: bool,
    pub points: Vec<RoutePoint>,
    pub climbs: Vec<Climb>,
    pub steady_sections: Vec<Climb>,
    pub traversals: Vec<Traversal>,
    /// End to end in route metres; empty means asphalt all the way.
    pub surfaces: Vec<SurfaceStretch>,
    /// The timed segments, in order round a lap.
    pub segments: Vec<RouteSegment>,
    /// Where one road meets the next, in route metres round a lap.
    pub junctions_m: Vec<f64>,
}

impl Route {
    pub const SPACING: f64 = 10.0;
    pub const GRADE_SMOOTHING_M: f64 = 50.0;
    pub const STEADY_MIN_M: f64 = 1000.0;
    pub const STEADY_BAND: f64 = 0.03;
    const WIDTH_EASE_M: f64 = 40.0;

    /// A route through these road samples, resampled every `SPACING` metres; a loop's last sample meets its first.
    pub fn new(id: &str, name: &str, samples: &[RoadSample], is_loop: bool) -> Self {
        let mut line = if is_loop { resample_evenly(samples) } else { resample(samples) };
        if is_loop && line.len() > 1 {
            line.pop();
        }
        let n = line.len();
        let points = (0..n)
            .map(|i| {
                let a = line[i];
                let next = if is_loop { Some(line[(i + 1) % n]) } else { line.get(i + 1).copied() };
                let heading = match next {
                    Some(b) => (b.y - a.y).atan2(b.x - a.x),
                    None => {
                        let p = line[i.saturating_sub(1)];
                        (a.y - p.y).atan2(a.x - p.x)
                    }
                };
                RoutePoint {
                    distance_m: i as f64 * Self::SPACING,
                    x: a.x,
                    y: a.y,
                    elevation_m: a.elevation_m,
                    grade: (next.unwrap_or(a).elevation_m - a.elevation_m) / Self::SPACING,
                    heading,
                }
            })
            .collect();
        Self::from_points(id, name, points, is_loop)
    }

    /// A route from points already every `SPACING` metres; climbs and steady stretches are found from them.
    pub fn from_points(id: &str, name: &str, points: Vec<RoutePoint>, is_loop: bool) -> Self {
        let climbs = find_climbs(&points, is_loop);
        let steady_sections = find_steady_sections(&points, &climbs, is_loop);
        Self { id: id.into(), name: name.into(), is_loop, points, climbs, steady_sections, ..Default::default() }
    }

    pub fn length_m(&self) -> f64 {
        let n = self.points.len() as f64;
        (if self.is_loop { n } else { n - 1.0 }) * Self::SPACING
    }

    pub fn summit_m(&self) -> Option<f64> {
        self.segments.iter().filter(|s| s.segment.kind == SegmentKind::Climb).map(|s| s.end_m).reduce(f64::max)
    }

    pub fn gain_m(&self) -> f64 {
        self.points.windows(2).fold(0.0, |t, w| t + (w[1].elevation_m - w[0].elevation_m).max(0.0))
    }

    /// Wrapped onto a loop for laps, held to the ends of an open route.
    pub fn wrap(&self, distance_m: f64) -> f64 {
        let length = self.length_m();
        if !self.is_loop {
            return distance_m.max(0.0).min(length);
        }
        (distance_m % length + length) % length
    }

    pub fn point(&self, distance_m: f64) -> RoutePoint {
        self.points[(self.points.len() - 1).min((self.wrap(distance_m) / Self::SPACING) as usize)]
    }

    /// Interpolated position and height, so the rider and the camera glide rather than step.
    pub fn position(&self, distance_m: f64) -> RoutePosition {
        let d = self.wrap(distance_m) / Self::SPACING;
        let n = self.points.len();
        let i = (n - 1).min(d as usize);
        let f = d - i as f64;
        let a = self.points[i];
        let b = self.points[if self.is_loop { (i + 1) % n } else { (n - 1).min(i + 1) }];
        let turn = remainder(b.heading - a.heading, 2.0 * std::f64::consts::PI);
        RoutePosition {
            x: a.x + (b.x - a.x) * f,
            y: a.y + (b.y - a.y) * f,
            elevation_m: a.elevation_m + (b.elevation_m - a.elevation_m) * f,
            heading: a.heading + turn * f,
        }
    }

    pub fn elevation(&self, distance_m: f64) -> f64 {
        self.position(distance_m).elevation_m
    }

    /// The grade the trainer simulates: the average over the next `ahead` metres, so the road has no steps.
    pub fn smoothed_grade(&self, distance_m: f64, ahead: f64) -> f64 {
        let from = self.wrap(distance_m);
        let to = if self.is_loop { from + ahead } else { self.length_m().min(from + ahead) };
        if !(to > from + 1.0) {
            return self.point(from).grade;
        }
        (self.elevation(to) - self.elevation(from)) / (to - from)
    }

    /// `smoothed_grade` over the default 50 m.
    pub fn grade(&self, distance_m: f64) -> f64 {
        self.smoothed_grade(distance_m, Self::GRADE_SMOOTHING_M)
    }

    pub fn climb_near(&self, distance_m: f64, within: f64) -> Option<&Climb> {
        let d = self.wrap(distance_m);
        self.climbs.iter().find(|c| d >= c.start_m - within && d < c.end_m())
    }

    pub fn steady_section(&self, distance_m: f64) -> Option<&Climb> {
        let d = self.wrap(distance_m);
        self.steady_sections.iter().find(|c| d >= c.start_m && d < c.end_m())
    }

    pub fn stretch(&self, distance_m: f64) -> Option<&SurfaceStretch> {
        let d = self.wrap(distance_m);
        let (mut low, mut high) = (0i64, self.surfaces.len() as i64 - 1);
        while low <= high {
            let mid = (low + high) / 2;
            let s = &self.surfaces[mid as usize];
            if d < s.start_m {
                high = mid - 1;
            } else if d >= s.end_m {
                low = mid + 1;
            } else {
                return Some(s);
            }
        }
        None
    }

    pub fn surface(&self, distance_m: f64) -> RoadSurface {
        self.stretch(distance_m).map(|s| s.surface).unwrap_or_default()
    }

    /// Half the road's width, eased over 40 m either side of a change so the road narrows rather than steps.
    pub fn half_width(&self, distance_m: f64) -> f64 {
        let step = Self::WIDTH_EASE_M / 2.0;
        let mut total = 0.0;
        for k in 0..5 {
            let side = -Self::WIDTH_EASE_M + k as f64 * step;
            total += self.stretch(distance_m + side).map(|s| s.half_width).unwrap_or(ROAD_HALF_WIDTH);
        }
        total / 5.0
    }

    /// How far the riders' lanes move towards the centre line on a road narrower than a main road.
    pub fn lane_shift(&self, distance_m: f64) -> f64 {
        (ROAD_HALF_WIDTH - self.half_width(distance_m)).max(0.0) * 0.95
    }

    /// The next segment whose start is ahead of `distance` (laps included) and how far off it is.
    pub fn segment_ahead(&self, distance: f64) -> Option<(&RouteSegment, f64)> {
        if self.segments.is_empty() {
            return None;
        }
        if !self.is_loop || self.length_m() <= 0.0 {
            return self.segments.iter().find(|s| s.start_m > distance).map(|s| (s, s.start_m - distance));
        }
        let lap = (distance / self.length_m()).floor() * self.length_m();
        let into = distance - lap;
        if let Some(next) = self.segments.iter().find(|s| s.start_m > into) {
            return Some((next, next.start_m - into));
        }
        self.segments.first().map(|s| (s, s.start_m + self.length_m() - into))
    }

    /// The kilometre of a climb segment the rider is on, as its boards read it.
    pub fn climb_kilometre(&self, distance_m: f64) -> Option<ClimbKilometre> {
        let d = self.wrap(distance_m);
        let climb = self.segments.iter().find(|s| s.segment.kind == SegmentKind::Climb && d >= s.start_m && d < s.end_m)?;
        ClimbKilometre::boards(climb.start_m, climb.end_m, |m| self.elevation(m)).into_iter().rev().find(|b| b.start_m <= d)
    }
}

fn resample(samples: &[RoadSample]) -> Vec<RoadSample> {
    let Some(&first) = samples.first() else { return vec![] };
    let mut previous = first;
    let mut out = vec![previous];
    let mut carried = 0.0;
    for &sample in &samples[1..] {
        let mut segment = (sample.x - previous.x).hypot(sample.y - previous.y);
        while carried + segment >= Route::SPACING && segment > 0.0 {
            let w = (Route::SPACING - carried) / segment;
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
fn resample_evenly(samples: &[RoadSample]) -> Vec<RoadSample> {
    let lengths: Vec<f64> = samples.windows(2).map(|w| (w[1].x - w[0].x).hypot(w[1].y - w[0].y)).collect();
    let total: f64 = lengths.iter().fold(0.0, |a, b| a + b);
    let count = ((total / Route::SPACING).round() as i64).max(1);
    let mut out = Vec::with_capacity(count as usize + 1);
    let (mut segment, mut walked) = (0usize, 0.0);
    for k in 0..count {
        let target = k as f64 * total / count as f64;
        while segment + 1 < lengths.len() && walked + lengths[segment] < target {
            walked += lengths[segment];
            segment += 1;
        }
        let w = if lengths[segment] > 0.0 { (target - walked) / lengths[segment] } else { 0.0 };
        let (a, b) = (samples[segment], samples[segment + 1]);
        out.push(RoadSample {
            x: a.x + (b.x - a.x) * w,
            y: a.y + (b.y - a.y) * w,
            elevation_m: a.elevation_m + (b.elevation_m - a.elevation_m) * w,
        });
    }
    if let Some(&last) = samples.last() {
        out.push(last);
    }
    out
}

pub(crate) fn smooth(values: &[f64], radius: i64, wrapping: bool) -> Vec<f64> {
    let n = values.len() as i64;
    (0..n)
        .map(|i| {
            let mut sum = 0.0;
            for j in i - radius..=i + radius {
                let k = if wrapping { ((j % n) + n) % n } else { j.max(0).min(n - 1) };
                sum += values[k as usize];
            }
            sum / (2 * radius + 1) as f64
        })
        .collect()
}

fn max_grade(points: &[RoutePoint]) -> f64 {
    points.iter().map(|p| p.grade).reduce(f64::max).unwrap_or(0.0)
}

/// Stretches averaging 3% or more over at least 400 m, merged across short flattenings.
fn find_climbs(points: &[RoutePoint], is_loop: bool) -> Vec<Climb> {
    let grades = smooth(&points.iter().map(|p| p.grade).collect::<Vec<_>>(), 10, is_loop);
    let mut climbs = vec![];
    let mut start: Option<usize> = None;
    for (i, &grade) in grades.iter().enumerate() {
        if grade >= CLIMB_GRADE && start.is_none() {
            start = Some(i);
        }
        if grade < CLIMB_GRADE * 0.6 || i == grades.len() - 1 {
            if let Some(s) = start {
                let length = (i - s) as f64 * Route::SPACING;
                let gain = points[i].elevation_m - points[s].elevation_m;
                if length >= 400.0 && gain / length >= CLIMB_GRADE {
                    climbs.push(Climb {
                        start_m: points[s].distance_m,
                        length_m: length,
                        average_grade: gain / length,
                        max_grade: max_grade(&points[s..=i]),
                    });
                }
                start = None;
            }
        }
    }
    climbs
}

/// Greedy windows inside each climb whose 200 m grade stays within the steady band.
fn find_steady_sections(points: &[RoutePoint], climbs: &[Climb], is_loop: bool) -> Vec<Climb> {
    let grades = smooth(&points.iter().map(|p| p.grade).collect::<Vec<_>>(), 10, is_loop);
    let mut out = vec![];
    for climb in climbs {
        let first = (climb.start_m / Route::SPACING) as usize;
        let last = (points.len() - 1).min((climb.end_m() / Route::SPACING) as usize);
        let mut i = first;
        while i < last {
            if grades[i] < CLIMB_GRADE {
                i += 1;
                continue;
            }
            let (mut low, mut high, mut j) = (grades[i], grades[i], i);
            while j < last {
                let g = grades[j + 1];
                if !(g >= CLIMB_GRADE && high.max(g) - low.min(g) <= Route::STEADY_BAND) {
                    break;
                }
                low = low.min(g);
                high = high.max(g);
                j += 1;
            }
            let length = (j - i) as f64 * Route::SPACING;
            if length >= Route::STEADY_MIN_M {
                let gain = points[j].elevation_m - points[i].elevation_m;
                out.push(Climb {
                    start_m: points[i].distance_m,
                    length_m: length,
                    average_grade: gain / length,
                    max_grade: max_grade(&points[i..=j]),
                });
            }
            i = j + 1;
        }
    }
    out
}
