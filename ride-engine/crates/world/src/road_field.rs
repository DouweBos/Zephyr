//! Distance to a road on a 60 m grid, and the road's height over the ground at its nearest point, carried outwards
//! by a two-pass chamfer (ZephyrKit `RoadField`).

use crate::road::RoadSample;
use crate::shapes::Grid;

pub struct RoadField {
    pub distance: Grid<f32>,
    pub lift: Grid<f32>,
}

impl RoadField {
    pub fn new(road: &[RoadSample], ground: impl Fn(f64, f64) -> Option<f64>, b: (f64, f64, f64, f64)) -> Self {
        let (min_x, min_y, max_x, max_y) = b;
        let step = 60.0;
        let nx = ((max_x - min_x) / step) as i64 + 2;
        let ny = ((max_y - min_y) / step) as i64 + 2;
        let mut d = vec![f32::MAX; (nx * ny) as usize];
        let mut lift = vec![0f32; (nx * ny) as usize];
        for s in road {
            let above = (s.elevation_m - ground(s.x, s.y).unwrap_or(s.elevation_m)) as f32;
            let ci = ((s.x - min_x) / step).round() as i64;
            let cj = ((s.y - min_y) / step).round() as i64;
            for j in (cj - 1).max(0)..=(ny - 1).min(cj + 1) {
                for i in (ci - 1).max(0)..=(nx - 1).min(ci + 1) {
                    let dist = (min_x + i as f64 * step - s.x).hypot(min_y + j as f64 * step - s.y) as f32;
                    let k = (j * nx + i) as usize;
                    if dist < d[k] {
                        d[k] = dist;
                        lift[k] = above;
                    }
                }
            }
        }
        let a = step as f32;
        let diagonal = (step * 2f64.sqrt()) as f32;
        let mut relax = |k: i64, n: i64, cost: f32| {
            let (k, n) = (k as usize, n as usize);
            if d[n] + cost < d[k] {
                d[k] = d[n] + cost;
                lift[k] = lift[n];
            }
        };
        for j in 0..ny {
            for i in 0..nx {
                let k = j * nx + i;
                if i > 0 {
                    relax(k, k - 1, a);
                }
                if j > 0 {
                    relax(k, k - nx, a);
                    if i > 0 {
                        relax(k, k - nx - 1, diagonal);
                    }
                    if i < nx - 1 {
                        relax(k, k - nx + 1, diagonal);
                    }
                }
            }
        }
        for j in (0..ny).rev() {
            for i in (0..nx).rev() {
                let k = j * nx + i;
                if i < nx - 1 {
                    relax(k, k + 1, a);
                }
                if j < ny - 1 {
                    relax(k, k + nx, a);
                    if i < nx - 1 {
                        relax(k, k + nx + 1, diagonal);
                    }
                    if i > 0 {
                        relax(k, k + nx - 1, diagonal);
                    }
                }
            }
        }
        let grid = |values| Grid { min_x, min_y, step, nx: nx as usize, ny: ny as usize, values };
        Self { distance: grid(d), lift: grid(lift) }
    }
}
