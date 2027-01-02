//! A region's own surface over its rolling relief, opt-in from the design's `surface`: a gentle tilt, low dunes and
//! washes cut into it (dry channels up to canyons), each weighted by the region's share so it fades at its border.
use crate::design::{RegionSurface, Wash};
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
