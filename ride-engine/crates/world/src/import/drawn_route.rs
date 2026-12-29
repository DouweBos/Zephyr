//! A route the rider draws in the route builder: their points, the roads between them, and whether it closes into
//! a loop or rides out and back. It becomes a GPX track for the island builder (ZephyrKit `DrawnRoute`).

use super::geo::GeoFrame;
use super::gpx::{GpxPoint, GpxTrack, MAX_LENGTH_M, MIN_LENGTH_M};
use super::router::{Leg, Point};
use crate::road::sample;
use crate::route::{Route, RouteStyle};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum Shape {
    /// Ridden to its end and back, as every route that isn't a loop rides.
    #[default]
    OutAndBack,
    /// The last point routed back to the first.
    Loop,
}

impl Shape {
    pub fn raw(self) -> &'static str {
        match self {
            Self::OutAndBack => "outAndBack",
            Self::Loop => "loop",
        }
    }

    pub fn named(s: &str) -> Option<Self> {
        match s {
            "outAndBack" => Some(Self::OutAndBack),
            "loop" => Some(Self::Loop),
            _ => None,
        }
    }
}

/// The points and shape, kept with a built route so the builder can reopen it.
#[derive(Clone, Debug, PartialEq)]
pub struct Plan {
    pub points: Vec<Point>,
    pub shape: Shape,
    /// The name the rider typed, if any.
    pub name: Option<String>,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct DrawnRoute {
    waypoints: Vec<Point>,
    /// `legs[i]` joins `waypoints[i]` to `waypoints[i + 1]`.
    legs: Vec<Leg>,
    /// For a loop, the way from the last point back to the first.
    closing: Option<Leg>,
    shape: Shape,
    line: Vec<Point>,
    drawn_m: f64,
}

fn trimmed(name: &str) -> Option<String> {
    Some(name.trim().to_string()).filter(|n| !n.is_empty())
}

impl DrawnRoute {
    pub fn waypoints(&self) -> &[Point] {
        &self.waypoints
    }
    pub fn legs(&self) -> &[Leg] {
        &self.legs
    }
    pub fn closing(&self) -> Option<&Leg> {
        self.closing.as_ref()
    }
    pub fn shape(&self) -> Shape {
        self.shape
    }
    /// The whole line as ridden, joints not repeated, a loop's closing way included and spurs cut at the joints.
    pub fn line(&self) -> &[Point] {
        &self.line
    }
    /// The line's length, spurs cut.
    pub fn drawn_m(&self) -> f64 {
        self.drawn_m
    }
    pub fn is_empty(&self) -> bool {
        self.waypoints.is_empty()
    }

    pub fn set_shape(&mut self, shape: Shape) {
        self.shape = shape;
        self.rejoin();
    }

    /// Starts again from one point, keeping the shape.
    pub fn start(&mut self, point: Point) {
        self.clear();
        self.waypoints = vec![point];
        self.rejoin();
    }

    /// The next point, reached along `leg`; a loop's closing way is worked out again for it.
    pub fn add(&mut self, leg: Leg) {
        let Some(&end) = leg.points.last() else { return };
        self.waypoints.push(end);
        self.legs.push(leg);
        self.closing = None;
        self.rejoin();
    }

    pub fn close(&mut self, leg: Option<Leg>) {
        self.closing = leg;
        self.rejoin();
    }

    /// Takes the last point off.
    pub fn undo(&mut self) {
        if self.waypoints.pop().is_none() {
            return;
        }
        self.legs.pop();
        self.closing = None;
        self.rejoin();
    }

    pub fn clear(&mut self) {
        *self = Self { shape: self.shape, ..Self::default() };
    }

    /// Moves point `k` to the end of `arriving` (or to `point` for the first), with the legs either side routed again.
    pub fn move_point(&mut self, k: usize, point: Point, arriving: Option<Leg>, leaving: Option<Leg>) {
        if k >= self.waypoints.len() {
            return;
        }
        self.waypoints[k] = arriving.as_ref().and_then(|l| l.points.last().copied()).unwrap_or(point);
        if k > 0 {
            if let Some(a) = arriving {
                self.legs[k - 1] = a;
            }
        }
        if k < self.legs.len() {
            if let Some(l) = leaving {
                self.legs[k] = l;
            }
        }
        if k == 0 || k == self.waypoints.len() - 1 {
            self.closing = None;
        }
        self.rejoin();
    }

    /// A point inserted as point `k` (1 up to the number of points, that last into a loop's closing way).
    pub fn insert(&mut self, k: usize, arriving: Leg, leaving: Leg) {
        let Some(&point) = arriving.points.last() else { return };
        if k < 1 || k > self.waypoints.len() {
            return;
        }
        self.waypoints.insert(k, point);
        if k - 1 < self.legs.len() {
            self.legs[k - 1] = arriving;
            self.legs.insert(k, leaving);
        } else {
            self.legs.push(arriving);
            self.closing = Some(leaving);
        }
        self.rejoin();
    }

    /// Takes point `k` out, `joining` its neighbours where it had two.
    pub fn remove(&mut self, k: usize, joining: Option<Leg>) {
        if k >= self.waypoints.len() {
            return;
        }
        let last = self.waypoints.len() - 1;
        self.waypoints.remove(k);
        if k == 0 || k == last {
            if !self.legs.is_empty() {
                let at = if k == 0 { 0 } else { self.legs.len() - 1 };
                self.legs.remove(at);
            }
            self.closing = None;
        } else if let Some(j) = joining {
            self.legs[k - 1] = j;
            self.legs.remove(k);
        }
        self.rejoin();
    }

    pub fn plan(&self, name: &str) -> Plan {
        Plan { points: self.waypoints.clone(), shape: self.shape, name: trimmed(name) }
    }

    /// A loop needs its closing way before it's complete.
    pub fn needs_closing(&self) -> bool {
        self.shape == Shape::Loop && !self.legs.is_empty() && self.closing.is_none()
    }

    fn rejoin(&mut self) {
        let mut ridden: Vec<&Leg> = self.legs.iter().collect();
        if self.shape == Shape::Loop {
            ridden.extend(self.closing.as_ref());
        }
        if ridden.is_empty() {
            self.line = self.waypoints.iter().take(1).copied().collect();
            self.drawn_m = 0.0;
            return;
        }
        let runs: Vec<Vec<Point>> = ridden.iter().map(|l| l.points.clone()).collect();
        let (line, cut) = super::spurs::joined(&runs, self.shape == Shape::Loop && self.closing.is_some());
        self.line = line;
        self.drawn_m = ridden.iter().fold(0.0, |a, l| a + l.length_m) - cut;
    }

    /// A lap as it rides: a loop round once, anything else there and back.
    pub fn lap_m(&self) -> f64 {
        if self.shape == Shape::Loop { self.drawn_m } else { self.drawn_m * 2.0 }
    }

    /// Long and short enough to build, and closed if it's a loop.
    pub fn can_build(&self) -> bool {
        !self.needs_closing() && self.drawn_m >= MIN_LENGTH_M && self.drawn_m <= MAX_LENGTH_M
    }

    /// The line as a GPX track with no heights, so the terrain shapes its road.
    pub fn track(&self, name: &str) -> GpxTrack {
        GpxTrack::new(trimmed(name), self.line.iter().map(|p| GpxPoint { lat: p.lat, lon: p.lon, elevation_m: None }).collect())
    }

    /// The line every 10 m, as latitude and longitude, for its heights.
    pub fn resampled(&self) -> Vec<Point> {
        let track = self.track("");
        if track.points.len() < 2 {
            return self.line.clone();
        }
        let frame = track.frame();
        track.resampled(10.0, 0.0).iter().map(|p| frame.lat_lon(p.0, p.1)).map(|(lat, lon)| Point { lat, lon }).collect()
    }

    /// The drawn line as a route for its profile, with heights for each of `resampled`'s points.
    pub fn profile(&self, heights: &[f64]) -> Option<Route> {
        let track = self.track("");
        if track.points.len() < 2 {
            return None;
        }
        let line = track.resampled(10.0, 0.0);
        if line.len() != heights.len() || line.len() < 2 {
            return None;
        }
        let samples: Vec<_> = line.iter().zip(heights).map(|(p, &h)| sample(p.0, p.1, h)).collect();
        Some(Route::new("drawn", "", RouteStyle::Hills, &samples, false))
    }

    /// Climbing over a lap: a loop's rises, or an out-and-back's rises both ways.
    pub fn lap_gain_m(&self, heights: &[f64]) -> f64 {
        let (mut up, mut down) = (0.0, 0.0);
        for w in heights.windows(2) {
            if w[1] > w[0] { up += w[1] - w[0] } else { down += w[0] - w[1] }
        }
        if self.shape == Shape::Loop { up } else { up + down }
    }
}

/// Local metres for a run of points, for the spur cutting.
pub(super) fn frame_of(points: &[Point]) -> Option<GeoFrame> {
    points.first().map(|p| GeoFrame::new(p.lat, p.lon))
}
