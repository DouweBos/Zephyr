//! The curve a road is drawn along: Catmull-Rom through its samples, held at its ends (ZephyrKit `RoadCurve`,
//! `PavedRoads`). The road mesh and the riders' line both follow it, so nobody cuts a hairpin's chords.

use crate::road::{Road, RoadSample};
use crate::route::SPACING;
use crate::swift::{smax, smin};
use std::collections::HashMap;

/// Sub-steps a route takes along each road's curve before resampling: fine enough that its 10 m points sit on it.
pub const ROUTE_STEPS: usize = 10;

/// The point `t` (0...1) of the way from sample `i` to `i + 1`.
pub fn point(s: &[RoadSample], i: usize, t: f64) -> RoadSample {
    let at = |j: i64| s[(s.len() as i64 - 1).min(j.max(0)) as usize];
    let i = i as i64;
    let (p0, p1, p2, p3) = (at(i - 1), at(i), at(i + 1), at(i + 2));
    let cr = |a: f64, b: f64, c: f64, d: f64| {
        0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t)
    };
    RoadSample {
        x: cr(p0.x, p1.x, p2.x, p3.x),
        y: cr(p0.y, p1.y, p2.y, p3.y),
        elevation_m: p1.elevation_m + (p2.elevation_m - p1.elevation_m) * t,
    }
}

/// The curve as a polyline, `steps` points between each pair of samples, ending on the last sample.
pub fn dense(s: &[RoadSample], steps: usize) -> Vec<RoadSample> {
    if s.len() <= 1 {
        return s.to_vec();
    }
    let mut out = Vec::with_capacity((s.len() - 1) * steps + 1);
    for i in 0..s.len() - 1 {
        for k in 0..steps {
            out.push(point(s, i, k as f64 / steps as f64));
        }
    }
    out.push(s[s.len() - 1]);
    out
}

#[derive(Clone, Copy)]
struct Segment {
    ax: f64,
    ay: f64,
    bx: f64,
    by: f64,
    half_width: f64,
}

/// The paved roads a route rides, as drawn: each road's curve three steps a sample with its half-width, binned so the
/// nearest stretch of tarmac is quick to find.
pub struct PavedRoads {
    cells: HashMap<i64, Vec<Segment>>,
}

const CELL: f64 = 20.0;
/// The road mesh's steps between samples (`TerrainTiles.ribbonSteps`).
pub const DRAWN_STEPS: usize = 3;

fn keys(min_x: f64, max_x: f64, min_y: f64, max_y: f64) -> Vec<i64> {
    let mut out = vec![];
    for i in (min_x / CELL).floor() as i64..=(max_x / CELL).floor() as i64 {
        for j in (min_y / CELL).floor() as i64..=(max_y / CELL).floor() as i64 {
            out.push((i << 32) | (j as i32 as u32 as i64));
        }
    }
    out
}

impl PavedRoads {
    pub fn new(roads: &[&Road]) -> Self {
        let mut cells: HashMap<i64, Vec<Segment>> = HashMap::new();
        for road in roads {
            let line = dense(&road.samples, DRAWN_STEPS);
            for i in 0..line.len().saturating_sub(1) {
                let (a, b) = (line[i], line[i + 1]);
                let s = Segment { ax: a.x, ay: a.y, bx: b.x, by: b.y, half_width: road.half_width_at(i as f64 / DRAWN_STEPS as f64 * SPACING) };
                for key in keys(smin(a.x, b.x), smax(a.x, b.x), smin(a.y, b.y), smax(a.y, b.y)) {
                    cells.entry(key).or_default().push(s);
                }
            }
        }
        Self { cells }
    }

    /// How far past the paved edge a point lies; negative inside it.
    pub fn beyond(&self, x: f64, y: f64) -> f64 {
        let mut best = f64::INFINITY;
        for key in keys(x - 6.0, x + 6.0, y - 6.0, y + 6.0) {
            for s in self.cells.get(&key).map(|v| v.as_slice()).unwrap_or(&[]) {
                let (dx, dy) = (s.bx - s.ax, s.by - s.ay);
                let l2 = smax(1e-9, dx * dx + dy * dy);
                let t = smin(1.0, smax(0.0, ((x - s.ax) * dx + (y - s.ay) * dy) / l2));
                best = smin(best, (x - (s.ax + dx * t)).hypot(y - (s.ay + dy * t)) - s.half_width);
            }
        }
        best
    }
}
