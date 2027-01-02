//! What a ride reads from its route each tick: grade, surface, width, segments ahead (ZephyrKit `Ride/Route.swift`).
//! The sim re-exports `Route`, so these stay at parity with ZephyrKit through `cargo test -p sim`.

use crate::road::ROAD_HALF_WIDTH;
use crate::route::{self, Climb, Route, RoutePoint};
use crate::segments::{RouteSegment, SegmentKind};
use crate::surface::{RoadSurface, SurfaceStretch};
use crate::swift::{smax, smin};

impl Route {
    pub const SPACING: f64 = route::SPACING;
    pub const GRADE_SMOOTHING_M: f64 = 50.0;
    pub const STEADY_MIN_M: f64 = route::STEADY_MIN_M;
    pub const STEADY_BAND: f64 = route::STEADY_BAND;
    const WIDTH_EASE_M: f64 = 40.0;

    pub fn summit_m(&self) -> Option<f64> {
        self.segments.iter().filter(|s| s.segment.kind == SegmentKind::Climb).map(|s| s.end_m).reduce(f64::max)
    }

    pub fn point(&self, distance_m: f64) -> RoutePoint {
        self.points[(self.points.len() - 1).min((self.wrap(distance_m) / Self::SPACING) as usize)]
    }

    pub fn elevation(&self, distance_m: f64) -> f64 {
        self.position(distance_m).elevation_m
    }

    /// The height each gate lifts a profile past it, summed from the start: the near side's height less the far
    /// side's, so the far island's road carries on from where the near one left off.
    pub fn profile_lifts(&self) -> Vec<f64> {
        let at = |m: f64| self.points[((m / Self::SPACING).round() as usize).min(self.points.len() - 1)].elevation_m;
        let mut sum = 0.0;
        self.portals_m
            .iter()
            .map(|&g| {
                sum += at(g) - at(g + Self::SPACING);
                sum
            })
            .collect()
    }

    /// The height a profile draws at `distance_m`: the road's, lifted past each gate's middle, so a gate is a level
    /// join rather than a cliff down to the far island's sea or up to its foot.
    pub fn profile_elevation(&self, distance_m: f64) -> f64 {
        let d = self.wrap(distance_m);
        let passed = self.portals_m.iter().rposition(|&g| g + Self::SPACING / 2.0 <= d);
        self.elevation(d) + passed.map_or(0.0, |k| self.profile_lifts()[k])
    }

    /// The grade the trainer simulates: the average over the next `ahead` metres, so the road has no steps.
    pub fn smoothed_grade(&self, distance_m: f64, ahead: f64) -> f64 {
        let from = self.wrap(distance_m);
        let mut to = if self.is_loop { from + ahead } else { self.length_m().min(from + ahead) };
        // A gate is level, and the far island's heights are no slope: read only this side of it.
        if self.gate_at(from).is_some() {
            return 0.0;
        }
        if let Some(gate) = self.gate_between(from, to) {
            to = gate;
        }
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

    /// The track class under `distance_m` (`surface::TRACK_*`), 0 off a gravel track.
    pub fn track(&self, distance_m: f64) -> u8 {
        self.stretch(distance_m).map_or(0, |s| s.track)
    }

    pub fn surface(&self, distance_m: f64) -> RoadSurface {
        self.stretch(distance_m).map(|s| s.surface).unwrap_or_default()
    }

    /// Half the road's width, averaged over 40 m either side so the road narrows rather than steps, and the riders'
    /// lanes move across smoothly with it.
    pub fn half_width(&self, distance_m: f64) -> f64 {
        let (from, to) = (distance_m - Self::WIDTH_EASE_M, distance_m + Self::WIDTH_EASE_M);
        let (mut d, mut total) = (from, 0.0);
        while d < to - 1e-9 {
            let here = self.stretch(d);
            // To the end of this stretch, or the next metre where none is laid.
            let mut end = here.map(|s| d + (self.wrap_end(s, d) - d)).unwrap_or(d + 1.0);
            end = smin(to, smax(end, d + 1e-3));
            total += here.map(|s| s.half_width).unwrap_or(ROAD_HALF_WIDTH) * (end - d);
            d = end;
        }
        total / (to - from)
    }

    /// Where `stretch` (holding `d`) ends, in the same lap's metres as `d`.
    fn wrap_end(&self, stretch: &SurfaceStretch, d: f64) -> f64 {
        let local = self.wrap(d);
        d + smax(1e-3, stretch.end_m - local)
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
}
