//! A region's own surface over its rolling relief, opt-in from the design's `surface`: a gentle tilt, low dunes and
//! washes cut into it (dry channels up to canyons), each weighted by the region's share so it fades at its border.
use crate::design::{RegionEdge, RegionSurface, Wash};
use crate::land::km_line;
use crate::noise;
use crate::shapes::Polyline;
use crate::swift::smoothstep;

pub struct Surface {
    centre: (f64, f64),
    tilt: Option<((f64, f64), f64)>,
    dunes: Option<(f64, f64, (f64, f64))>,
    washes: Vec<(Polyline, Vec<f64>, f64)>,
}

/// The unit vector a compass bearing points, in the map's x east, y north.
fn heading(degrees: f64) -> (f64, f64) {
    let (s, c) = degrees.to_radians().sin_cos();
    (s, c)
}

impl Surface {
    pub fn new(plan: &RegionSurface, polygon: &[Vec<f64>]) -> Self {
        let n = polygon.len().max(1) as f64;
        let centre = (polygon.iter().map(|p| p[0]).sum::<f64>() / n * 1000.0, polygon.iter().map(|p| p[1]).sum::<f64>() / n * 1000.0);
        Self {
            centre,
            tilt: plan.tilt.map(|[bearing, per_km]| (heading(bearing), per_km)),
            dunes: plan.dunes.map(|[height, wavelength, bearing]| (height, wavelength * 1000.0, heading(bearing))),
            washes: plan.washes.iter().filter(|w| w.line.len() >= 2).map(|w: &Wash| (km_line(&w.line), w.line.iter().map(|q| q.get(2).copied().unwrap_or(0.0)).collect(), w.width * 500.0)).collect(),
        }
    }

    /// Metres over (or under) the region's relief at a point.
    pub fn at(&self, x: f64, y: f64) -> f64 {
        let mut h = 0.0;
        if let Some((dir, per_km)) = self.tilt {
            // Falling toward the bearing, level through the region's middle.
            h -= per_km * ((x - self.centre.0) * dir.0 + (y - self.centre.1) * dir.1) / 1000.0;
        }
        if let Some((height, wavelength, wind)) = self.dunes {
            // Crests across the wind, a long stoss and a short steep lee, wandering and fading in patches.
            let warp = noise::fbm(x / 1700.0, y / 1700.0, 3, 0xD0E5) * 1.4;
            let f = ((x * wind.0 + y * wind.1) / wavelength + warp).rem_euclid(1.0);
            let profile = smoothstep(0.0, 0.72, f) * (1.0 - smoothstep(0.72, 1.0, f));
            let patch = smoothstep(-0.2, 0.5, noise::fbm(x / 2300.0, y / 2300.0, 2, 0xD0E6));
            h += height * profile * patch;
        }
        for (line, depths, half) in &self.washes {
            if line.is_far(x, y, half * 2.4) {
                continue;
            }
            let (d, segment, t) = line.nearest(x, y);
            let depth = depths[segment] + (depths[(depths.len() - 1).min(segment + 1)] - depths[segment]) * t;
            // A flat floor, steep walls, then a talus apron below the rim.
            let wander = 1.0 + 0.2 * noise::fbm(x / 400.0, y / 400.0, 2, 0xA5E1);
            let d = d * wander;
            h -= depth * (0.7 * smoothstep(*half, half * 0.35, d) + 0.3 * smoothstep(half * 2.4, *half, d));
        }
        h
    }
}

/// A region's sharp edge: how much of a point's ground the region takes over, from its signed distance to the border.
pub struct Edge {
    cliff: f64,
    talus: f64,
    lines: Vec<Polyline>,
}

/// Past this far from an edge's line the border blends as usual, metres; within `SHARP_NEAR` it's wholly sharp.
const SHARP_FAR: f64 = 900.0;
const SHARP_NEAR: f64 = 300.0;

impl Edge {
    pub fn new(plan: &RegionEdge) -> Self {
        Self { cliff: plan.cliff.max(10.0), talus: plan.talus.max(0.0), lines: plan.lines.iter().filter(|l| l.len() >= 2).map(|l| km_line(l)).collect() }
    }

    /// How far out from the border it reaches, metres.
    pub fn reach(&self) -> f64 {
        1.5 * self.cliff + 1.4 * self.talus
    }

    /// How sharp the border is at a point `d` from it (inside positive): 1 along the edge's lines and straight in or out
    /// from them (everywhere without any lines), 0 far from them.
    pub fn sharpness(&self, x: f64, y: f64, d: f64) -> f64 {
        if self.lines.is_empty() {
            return 1.0;
        }
        // Judged from the border point nearest: a point straight in from the line is as sharp however deep it lies.
        let reach = SHARP_FAR + d.abs();
        let near = self.lines.iter().filter(|l| !l.is_far(x, y, reach)).map(|l| l.nearest(x, y).0).fold(f64::MAX, f64::min);
        smoothstep(SHARP_FAR, SHARP_NEAR, near - d.abs())
    }

    /// The region's share of the ground at signed distance `d` (inside positive): all of it inside, so the top keeps
    /// its height to the border and breaks straight into the drop; outside, a steep cliff then a concave talus, the
    /// cliff's width changing along the edge from sheer to broken.
    pub fn share(&self, x: f64, y: f64, d: f64) -> f64 {
        if d >= 0.0 {
            return 1.0;
        }
        let vary = noise::fbm(x / 1200.0, y / 1200.0, 2, 0xED6E) * 0.5 + 0.5;
        let cliff = self.cliff * (0.4 + 1.1 * vary);
        let talus = self.talus * (0.6 + 0.8 * (1.0 - vary));
        let face = (1.0 + d / cliff).clamp(0.0, 1.0);
        let apron = if talus > 0.0 { (1.0 + (d + cliff) / talus).clamp(0.0, 1.0) } else { 0.0 };
        0.72 * face + 0.28 * apron * apron
    }
}
