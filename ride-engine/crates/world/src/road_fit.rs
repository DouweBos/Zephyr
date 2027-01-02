//! Aeolia's ground fitted to its roads: every road sample spreads its height over the ground round it, falling off
//! with its road's reach. Stored as weighted sums on a 20 m grid (ZephyrKit `RoadFit`).

use crate::land::Extent;
use crate::road::Road;
use crate::route::SPACING;
use crate::shapes::Field;

pub const GROUND_WEIGHT: f64 = 2.0;
pub const STEP: f64 = 20.0;
/// How far either side of a ford its dip is left out of the fit, metres.
pub const FORD_APPROACH_M: f64 = 60.0;

pub struct RoadFit {
    pub sums: Field,
}

impl RoadFit {
    pub fn new(roads: &[Road], e: Extent) -> Self {
        Self::new_skipping(roads, e, |_, _| false)
    }

    /// As `new`, leaving out the samples `skip` names: a road riding a dyke's crest, whose height is the dyke's own.
    pub fn new_skipping(roads: &[Road], e: Extent, skip: impl Fn(f64, f64) -> bool) -> Self {
        let nx = ((e.max_x - e.min_x) / STEP).ceil() as i64 + 1;
        let ny = ((e.max_y - e.min_y) / STEP).ceil() as i64 + 1;
        let mut values = vec![0f32; (nx * ny * 2) as usize];
        for road in roads {
            let sigma = road.reach_m;
            let reach = sigma * 2.5;
            let cells = (reach / STEP).ceil() as i64;
            for (k, s) in road.samples.iter().enumerate() {
                // Over water the bridge, under the hill the tunnel, down through a ford its dip: none pulls the ground
                // to the road, so the brook's valley stays the brook's.
                let m = k as f64 * SPACING;
                let fording = road.fords.iter().any(|&(a, b)| m > a - FORD_APPROACH_M && m < b + FORD_APPROACH_M);
                if road.is_bridge(m) || road.is_tunnel(m) || fording || skip(s.x, s.y) {
                    continue;
                }
                let ci = ((s.x - e.min_x) / STEP).round() as i64;
                let cj = ((s.y - e.min_y) / STEP).round() as i64;
                for j in (cj - cells).max(0)..=(ny - 1).min(cj + cells) {
                    for i in (ci - cells).max(0)..=(nx - 1).min(ci + cells) {
                        let dx = e.min_x + i as f64 * STEP - s.x;
                        let dy = e.min_y + j as f64 * STEP - s.y;
                        let d2 = dx * dx + dy * dy;
                        if d2 >= reach * reach {
                            continue;
                        }
                        let w = (-d2 / (2.0 * sigma * sigma)).exp() as f32;
                        let at = ((j * nx + i) * 2) as usize;
                        values[at] += w * s.elevation_m as f32;
                        values[at + 1] += w;
                    }
                }
            }
        }
        Self { sums: Field { min_x: e.min_x, min_y: e.min_y, step: STEP, nx: nx as usize, ny: ny as usize, channels: 2, values } }
    }

    /// The ground at a point given its height before the roads.
    pub fn fit(&self, x: f64, y: f64, ground: f64) -> f64 {
        if !self.sums.contains(x, y) {
            return ground;
        }
        let weight = self.sums.value(x, y, 1);
        if weight <= 0.01 {
            return ground;
        }
        (self.sums.value(x, y, 0) + GROUND_WEIGHT * ground) / (weight + GROUND_WEIGHT)
    }
}
