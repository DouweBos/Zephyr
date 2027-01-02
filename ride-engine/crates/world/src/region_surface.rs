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
    /// Points along the region's outline every 100 m, metres, each with its cliff's style (how ledged, how wide):
    /// a point outside takes them blended from the rim near it, so the profile holds steady down the drop.
    rim: Vec<(f64, f64, f64, f64)>,
}

/// Past this far from an edge's line the border blends as usual, metres; within `SHARP_NEAR` it's wholly sharp.
const SHARP_FAR: f64 = 900.0;
const SHARP_NEAR: f64 = 300.0;

impl Edge {
    pub fn new(plan: &RegionEdge, polygon: &[Vec<f64>]) -> Self {
        let closed: Vec<Vec<f64>> = polygon.iter().chain(polygon.first()).cloned().collect();
        let line = km_line(&closed);
        let mut rim = Vec::new();
        for w in line.points.windows(2) {
            let steps = ((w[1].x - w[0].x).hypot(w[1].y - w[0].y) / 100.0).ceil().max(1.0) as usize;
            for k in 0..steps {
                let t = k as f64 / steps as f64;
                let (x, y) = (w[0].x + (w[1].x - w[0].x) * t, w[0].y + (w[1].y - w[0].y) * t);
                let ledged = smoothstep(-0.12, 0.12, noise::fbm(x / 1300.0 + 0.37, y / 1300.0 + 0.61, 2, 0xED6F));
                rim.push((x, y, ledged, noise::fbm(x / 1200.0, y / 1200.0, 2, 0xED6E) * 0.5 + 0.5));
            }
        }
        Self { cliff: plan.cliff.max(10.0), talus: plan.talus.max(0.0), lines: plan.lines.iter().filter(|l| l.len() >= 2).map(|l| km_line(l)).collect(), rim }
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

    /// How ledged the cliff is and how wide, blended over the rim points near, nearest most.
    fn style(&self, x: f64, y: f64, d: f64) -> (f64, f64) {
        let reach = (d.abs() + 600.0).powi(2);
        let (mut ledged, mut vary, mut weight) = (0.0, 0.0, 0.0);
        for &(px, py, l, v) in &self.rim {
            let d2 = (px - x).powi(2) + (py - y).powi(2);
            if d2 > reach {
                continue;
            }
            let w = 1.0 / (d2 + 4.0e4).powi(2);
            ledged += w * l;
            vary += w * v;
            weight += w;
        }
        if weight > 0.0 { (ledged / weight, vary / weight) } else { (0.0, 0.5) }
    }

    /// The region's share of the ground at signed distance `d` (inside positive): all of it inside, so the top keeps
    /// its height to the border and breaks straight into the drop. Outside, the profile changes along the edge: in
    /// places a sheer caprock over a concave talus slope, in others stepped ledges with benches between, the cliff's
    /// width changing too, from sheer to broken.
    pub fn share(&self, x: f64, y: f64, d: f64) -> f64 {
        if d >= 0.0 {
            return 1.0;
        }
        let u = -d;
        let (ledged, vary) = self.style(x, y, d);
        let cliff = self.cliff * (0.5 + 1.0 * vary);
        let talus = self.talus * (0.6 + 0.8 * (1.0 - vary));
        // A caprock: nearly half the drop in a sheer band, then a slope of fallen rock easing out at its foot.
        let band = 0.2 * cliff;
        let caprock = if u < band { 1.0 - 0.45 * smoothstep(0.0, band, u) } else { 0.55 * (1.0 - ((u - band) / (cliff + talus - band)).min(1.0)).powi(2) };
        // Ledges: three steep steps of unequal width, each ending in a bench, over the cliff and most of the talus,
        // then the rest of the talus as an apron.
        let span = cliff + 0.7 * talus;
        let widths: [f64; 3] = std::array::from_fn(|k| 0.6 + 0.8 * (noise::fbm(x / 1800.0, y / 1800.0, 2, 0xED70 + k as u64) * 0.5 + 0.5));
        let total: f64 = widths.iter().sum();
        let (mut start, mut ledges) = (0.0, 1.0);
        for w in widths {
            let w = span * w / total;
            ledges -= 0.24 * smoothstep(start, start + 0.22 * w, u) + 0.05 * ((u - start) / w).clamp(0.0, 1.0);
            start += w;
        }
        let ledges = if u < span { ledges } else { 0.13 * (1.0 - ((u - span) / (0.3 * talus).max(1.0)).min(1.0)).powi(2) };
        caprock + (ledges - caprock) * ledged
    }
}
