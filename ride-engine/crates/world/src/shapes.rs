//! Plane geometry for the authored world, in metres, and the grids the ground is read from.

use crate::swift::{smax, smin};

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct P {
    pub x: f64,
    pub y: f64,
}

pub fn p(x: f64, y: f64) -> P {
    P { x, y }
}

fn bounds(points: &[P]) -> (f64, f64, f64, f64) {
    let fold = |f: fn(f64, f64) -> f64, g: fn(&P) -> f64| points.iter().map(g).reduce(f).unwrap_or(0.0);
    (fold(smin, |p| p.x), fold(smin, |p| p.y), fold(smax, |p| p.x), fold(smax, |p| p.y))
}

#[derive(Clone, Debug)]
pub struct Polygon {
    pub points: Vec<P>,
    pub min_x: f64,
    pub min_y: f64,
    pub max_x: f64,
    pub max_y: f64,
}

impl Polygon {
    pub fn new(points: Vec<P>) -> Self {
        let (min_x, min_y, max_x, max_y) = bounds(&points);
        Self { points, min_x, min_y, max_x, max_y }
    }

    /// From kilometre pairs.
    pub fn km(km: &[Vec<f64>]) -> Self {
        Self::new(km.iter().map(|q| p(q[0] * 1000.0, q[1] * 1000.0)).collect())
    }

    /// Signed distance to the edge, positive inside, and the edge index and share along it of the nearest point.
    pub fn signed_distance(&self, x: f64, y: f64) -> (f64, usize, f64) {
        let pts = &self.points;
        let (mut best2, mut edge, mut along, mut inside) = (f64::INFINITY, 0, 0.0, false);
        if pts.is_empty() {
            return (-f64::INFINITY, 0, 0.0);
        }
        let mut j = pts.len() - 1;
        for i in 0..pts.len() {
            let (ax, ay, bx, by) = (pts[j].x, pts[j].y, pts[i].x, pts[i].y);
            if (by > y) != (ay > y) && x < (ax - bx) * (y - by) / (ay - by) + bx {
                inside = !inside;
            }
            let (ex, ey) = (bx - ax, by - ay);
            let l2 = ex * ex + ey * ey;
            let t = if l2 > 0.0 { smin(1.0, smax(0.0, ((x - ax) * ex + (y - ay) * ey) / l2)) } else { 0.0 };
            let (dx, dy) = (x - ax - ex * t, y - ay - ey * t);
            let d2 = dx * dx + dy * dy;
            if d2 < best2 {
                best2 = d2;
                edge = j;
                along = t;
            }
            j = i;
        }
        let best = best2.sqrt();
        (if inside { best } else { -best }, edge, along)
    }

    /// Signed distance only, skipping polygons far from the point.
    pub fn distance(&self, x: f64, y: f64, beyond: f64) -> f64 {
        if x < self.min_x - beyond || x > self.max_x + beyond || y < self.min_y - beyond || y > self.max_y + beyond {
            return -beyond;
        }
        self.signed_distance(x, y).0
    }
}

/// A line through points, read at the nearest point.
#[derive(Clone, Debug)]
pub struct Polyline {
    pub points: Vec<P>,
    pub min_x: f64,
    pub min_y: f64,
    pub max_x: f64,
    pub max_y: f64,
}

impl Polyline {
    pub fn new(points: Vec<P>) -> Self {
        let (min_x, min_y, max_x, max_y) = bounds(&points);
        Self { points, min_x, min_y, max_x, max_y }
    }

    /// Distance to the line, and which segment and how far along it the nearest point lies.
    pub fn nearest(&self, x: f64, y: f64) -> (f64, usize, f64) {
        let p = &self.points;
        let n = p.len();
        let (mut best2, mut segment, mut along) = (f64::INFINITY, 0, 0.0);
        for i in 0..(n.saturating_sub(1)).max(1) {
            let k = (i + 1).min(n - 1);
            let (ax, ay, bx, by) = (p[i].x, p[i].y, p[k].x, p[k].y);
            let (ex, ey) = (bx - ax, by - ay);
            let l2 = ex * ex + ey * ey;
            let t = if l2 > 0.0 { smin(1.0, smax(0.0, ((x - ax) * ex + (y - ay) * ey) / l2)) } else { 0.0 };
            let (dx, dy) = (x - ax - ex * t, y - ay - ey * t);
            let d2 = dx * dx + dy * dy;
            if d2 < best2 {
                best2 = d2;
                segment = i;
                along = t;
            }
        }
        (best2.sqrt(), segment, along)
    }

    pub fn is_far(&self, x: f64, y: f64, margin: f64) -> bool {
        x < self.min_x - margin || x > self.max_x + margin || y < self.min_y - margin || y > self.max_y + margin
    }
}

/// Distance from a point to a segment, and how far along it the nearest point is (0 at `a`).
pub fn segment(x: f64, y: f64, a: P, b: P) -> (f64, f64) {
    let (ex, ey) = (b.x - a.x, b.y - a.y);
    let l2 = ex * ex + ey * ey;
    let t = if l2 > 0.0 { smin(1.0, smax(0.0, ((x - a.x) * ex + (y - a.y) * ey) / l2)) } else { 0.0 };
    ((x - a.x - ex * t).hypot(y - a.y - ey * t), t)
}

/// The larger of two heights, blended over `k` metres so crests meet the land without a crease.
pub fn smooth_max(a: f64, b: f64, k: f64) -> f64 {
    let h = smax(0.0, smin(1.0, 0.5 + 0.5 * (b - a) / k));
    a + (b - a) * h + k * h * (1.0 - h) * 0.5
}

/// A smooth maximum that never falls below either value: `smooth_max`'s blend with its full rounding term.
pub fn smooth_max_above(a: f64, b: f64, k: f64) -> f64 {
    let h = smax(0.0, smin(1.0, 0.5 + 0.5 * (b - a) / k));
    a + (b - a) * h + k * h * (1.0 - h)
}

/// Where two segments cross, as shares along each.
pub fn crossing(a: P, b: P, c: P, d: P) -> Option<(f64, f64)> {
    let (rx, ry, sx, sy) = (b.x - a.x, b.y - a.y, d.x - c.x, d.y - c.y);
    let den = rx * sy - ry * sx;
    if den.abs() <= 1e-9 {
        return None;
    }
    let t = ((c.x - a.x) * sy - (c.y - a.y) * sx) / den;
    let u = ((c.x - a.x) * ry - (c.y - a.y) * rx) / den;
    if (0.0..=1.0).contains(&t) && (0.0..=1.0).contains(&u) { Some((t, u)) } else { None }
}

/// A grid of values over the island, read between its points.
#[derive(Clone, Debug)]
pub struct Field {
    pub min_x: f64,
    pub min_y: f64,
    pub step: f64,
    pub nx: usize,
    pub ny: usize,
    pub channels: usize,
    pub values: Vec<f32>,
}

impl Field {
    /// Filled row by row (in parallel natively); each point gets `channels` zeroed values to write.
    pub fn fill<F>(min_x: f64, min_y: f64, max_x: f64, max_y: f64, step: f64, channels: usize, fill: F) -> Self
    where
        F: Fn(f64, f64, &mut [f32]) + Sync,
    {
        let nx = ((max_x - min_x) / step).ceil() as usize + 1;
        let ny = ((max_y - min_y) / step).ceil() as usize + 1;
        let mut values = vec![0f32; nx * ny * channels];
        let row = |(j, out): (usize, &mut [f32])| {
            let y = min_y + j as f64 * step;
            for i in 0..nx {
                fill(min_x + i as f64 * step, y, &mut out[i * channels..(i + 1) * channels]);
            }
        };
        #[cfg(not(target_arch = "wasm32"))]
        {
            use rayon::prelude::*;
            values.par_chunks_mut(nx * channels).enumerate().for_each(row);
        }
        #[cfg(target_arch = "wasm32")]
        values.chunks_mut(nx * channels).enumerate().for_each(row);
        Self { min_x, min_y, step, nx, ny, channels, values }
    }

    pub fn contains(&self, x: f64, y: f64) -> bool {
        let fx = (x - self.min_x) / self.step;
        let fy = (y - self.min_y) / self.step;
        fx >= 0.0 && fy >= 0.0 && fx <= (self.nx - 1) as f64 && fy <= (self.ny - 1) as f64
    }

    /// Bilinear, clamped to the edge.
    pub fn value(&self, x: f64, y: f64, channel: usize) -> f64 {
        let (nx, ny, c) = (self.nx, self.ny, self.channels);
        let fx = smin((nx - 1) as f64, smax(0.0, (x - self.min_x) / self.step));
        let fy = smin((ny - 1) as f64, smax(0.0, (y - self.min_y) / self.step));
        let i = (nx - 2).min(fx as usize);
        let j = (ny - 2).min(fy as usize);
        let tx = (fx - i as f64) as f32;
        let ty = (fy - j as f64) as f32;
        let v = &self.values;
        let a = v[(j * nx + i) * c + channel];
        let b = v[(j * nx + i + 1) * c + channel];
        let cc = v[((j + 1) * nx + i) * c + channel];
        let d = v[((j + 1) * nx + i + 1) * c + channel];
        ((a + (b - a) * tx) * (1.0 - ty) + (cc + (d - cc) * tx) * ty) as f64
    }

    /// Catmull-Rom across 4 x 4 points, so slopes stay smooth between them; clamped to the edge.
    pub fn smooth(&self, x: f64, y: f64, channel: usize) -> f64 {
        let fx = (x - self.min_x) / self.step;
        let fy = (y - self.min_y) / self.step;
        let i = fx.floor() as i64;
        let j = fy.floor() as i64;
        let (tx, ty) = (fx - i as f64, fy - j as f64);
        let (nx, ny) = (self.nx as i64, self.ny as i64);
        let at = |a: i64, b: i64| -> f64 {
            self.values[(((ny - 1).min(b.max(0)) * nx + (nx - 1).min(a.max(0))) as usize) * self.channels + channel] as f64
        };
        let cr = |p0: f64, p1: f64, p2: f64, p3: f64, t: f64| {
            p1 + 0.5 * t * (p2 - p0 + t * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3 + t * (3.0 * (p1 - p2) + p3 - p0)))
        };
        let rows: Vec<f64> = (-1..=2).map(|dj| cr(at(i - 1, j + dj), at(i, j + dj), at(i + 1, j + dj), at(i + 2, j + dj), tx)).collect();
        cr(rows[0], rows[1], rows[2], rows[3], ty)
    }
}

/// Values on a regular grid of posts, `step` metres apart from (min_x, min_y), row by row northwards.
#[derive(Clone, Debug)]
pub struct Grid<T> {
    pub min_x: f64,
    pub min_y: f64,
    pub step: f64,
    pub nx: usize,
    pub ny: usize,
    pub values: Vec<T>,
}

impl<T: Copy> Grid<T> {
    pub fn max_x(&self) -> f64 {
        self.min_x + (self.nx - 1) as f64 * self.step
    }
    pub fn max_y(&self) -> f64 {
        self.min_y + (self.ny - 1) as f64 * self.step
    }

    pub fn nearest(&self, x: f64, y: f64) -> Option<T> {
        let i = ((x - self.min_x) / self.step).round() as i64;
        let j = ((y - self.min_y) / self.step).round() as i64;
        if i < 0 || j < 0 || i >= self.nx as i64 || j >= self.ny as i64 {
            return None;
        }
        Some(self.values[j as usize * self.nx + i as usize])
    }
}

impl Grid<f32> {
    pub fn bilinear(&self, x: f64, y: f64) -> Option<f64> {
        let fx = (x - self.min_x) / self.step;
        let fy = (y - self.min_y) / self.step;
        if !(fx >= 0.0 && fy >= 0.0 && fx <= (self.nx - 1) as f64 && fy <= (self.ny - 1) as f64) {
            return None;
        }
        let i = (self.nx - 2).min(fx as usize);
        let j = (self.ny - 2).min(fy as usize);
        let tx = (fx - i as f64) as f32;
        let ty = (fy - j as f64) as f32;
        let v = &self.values;
        let nx = self.nx;
        let (a, b) = (v[j * nx + i], v[j * nx + i + 1]);
        let (c, d) = (v[(j + 1) * nx + i], v[(j + 1) * nx + i + 1]);
        Some(((a + (b - a) * tx) * (1.0 - ty) + (c + (d - c) * tx) * ty) as f64)
    }
}
