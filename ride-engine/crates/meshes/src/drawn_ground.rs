//! The ground as the finest terrain tiles draw it, so scenery stands on the 4 m triangles the renderer is sent
//! (app `Ride/World/DrawnGround.swift`).

use crate::mesh::WorldMesh;
use crate::simd::{normalize, v3};
use crate::World;
use world::route::SPACING;

pub use world::swift::smoothstep;

pub const STEP: f64 = 4.0;

/// Heights on the 4 m lattice over a region, worked out once up front, split into the same triangles as the tiles.
pub struct DrawnGround<'a> {
    w: &'a World,
    i0: i64,
    j0: i64,
    n: i64,
    heights: Vec<f64>,
}

impl<'a> DrawnGround<'a> {
    pub fn new(w: &'a World, min_x: f64, min_y: f64, size: f64) -> Self {
        let i0 = (min_x / STEP).floor() as i64 - 1;
        let j0 = (min_y / STEP).floor() as i64 - 1;
        let n = (size / STEP) as i64 + 4;
        let mut heights = vec![0.0; (n * n) as usize];
        for j in 0..n {
            for i in 0..n {
                heights[(j * n + i) as usize] = w.map.height((i0 + i) as f64 * STEP, (j0 + j) as f64 * STEP);
            }
        }
        Self { w, i0, j0, n, heights }
    }

    fn lattice(&self, i: i64, j: i64) -> f64 {
        let (li, lj) = (i - self.i0, j - self.j0);
        if li < 0 || lj < 0 || li >= self.n || lj >= self.n {
            return self.w.map.height(i as f64 * STEP, j as f64 * STEP);
        }
        self.heights[(lj * self.n + li) as usize]
    }

    /// The drawn height at a point, and its triangle's normal's y.
    pub fn sample(&self, x: f64, y: f64) -> (f64, f32) {
        let (gx, gy) = (x / STEP, y / STEP);
        let (i, j) = (gx.floor() as i64, gy.floor() as i64);
        let (fx, fy) = (gx - i as f64, gy - j as f64);
        let (a, b, c, d) = (self.lattice(i, j), self.lattice(i + 1, j), self.lattice(i + 1, j + 1), self.lattice(i, j + 1));
        let (h, sx, sy) =
            if fx >= fy { (a + (b - a) * fx + (c - b) * fy, b - a, c - b) } else { (a + (d - a) * fy + (c - d) * fx, c - d, d - a) };
        let normal = normalize(v3((-sx / STEP) as f32, 1.0, (sy / STEP) as f32));
        (h, normal.y)
    }
}

/// The top of what's drawn at (`x`, `y`) in a tile whose road ribbon is lifted `lift`: the nearest road's ribbon where
/// it covers the ground, else the ground, so people stand on it rather than in it.
pub fn surface(x: f64, y: f64, w: &World, ground: Option<&DrawnGround>, lift: f64) -> f64 {
    let below = ground.map_or_else(|| w.map.height(x, y), |g| g.sample(x, y).0);
    let Some(hit) = w.map.nearest_road(x, y) else { return below };
    let road = &w.map.roads[hit.road];
    let last = road.samples.len() - 1;
    let i = (hit.along_m / SPACING) as usize;
    let mut ribbon = WorldMesh::default();
    crate::tiles::ribbon(road, i.saturating_sub(2), last.min(i + 3), lift, &mut ribbon);
    world::swift::smax(below, ribbon.top(x as f32, -y as f32).map_or(below, |t| t as f64))
}
