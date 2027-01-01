//! The ground as the finest terrain tiles draw it, so scenery stands on the 2 m triangles the renderer is sent
//! (app `Ride/World/DrawnGround.swift`).

use crate::mesh::WorldMesh;
use crate::simd::{normalize, v3};
use crate::World;
use std::collections::HashMap;
use std::sync::Mutex;
use world::route::SPACING;

pub use world::swift::smoothstep;

pub const STEP: f64 = crate::tiles::SIZES[0] / crate::tiles::CELLS[0] as f64;

/// Heights on the 2 m lattice over a region, worked out once up front, split into the same triangles as the tiles,
/// or the 4 m ones of a block away from the roads (`tiles::coarse_blocks`).
pub struct DrawnGround<'a> {
    w: &'a World,
    i0: i64,
    j0: i64,
    n: i64,
    heights: Vec<f64>,
    /// Whether each 4 m block (by its lower lattice corner) is drawn coarse, found as samples first land in it.
    blocks: Mutex<HashMap<(i64, i64), bool>>,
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
        Self { w, i0, j0, n, heights, blocks: Mutex::new(HashMap::new()) }
    }

    /// A lattice vertex as the tile holding `block` draws it: inside or on the edge of a coarse block of that tile it
    /// lies on its triangles (a-b-c, a-c-d); a tile doesn't know its neighbours' blocks.
    fn lattice(&self, i: i64, j: i64, block: (i64, i64)) -> f64 {
        let cells = crate::tiles::CELLS[0] as i64;
        let coarse = |c: (i64, i64)| {
            c.0.div_euclid(cells) == block.0.div_euclid(cells) && c.1.div_euclid(cells) == block.1.div_euclid(cells) && self.is_coarse(c)
        };
        match (i & 1, j & 1) {
            (1, 1) if coarse((i - 1, j - 1)) => (self.raw(i - 1, j - 1) + self.raw(i + 1, j + 1)) / 2.0,
            (1, 0) if coarse((i - 1, j)) || coarse((i - 1, j - 2)) => (self.raw(i - 1, j) + self.raw(i + 1, j)) / 2.0,
            (0, 1) if coarse((i, j - 1)) || coarse((i - 2, j - 1)) => (self.raw(i, j - 1) + self.raw(i, j + 1)) / 2.0,
            _ => self.raw(i, j),
        }
    }

    fn raw(&self, i: i64, j: i64) -> f64 {
        let (li, lj) = (i - self.i0, j - self.j0);
        if li < 0 || lj < 0 || li >= self.n || lj >= self.n {
            return self.w.map.height(i as f64 * STEP, j as f64 * STEP);
        }
        self.heights[(lj * self.n + li) as usize]
    }

    /// The drawn height at a point, and its triangle's normal's y.
    pub fn sample(&self, x: f64, y: f64) -> (f64, f32) {
        let (mut gx, mut gy) = (x / STEP, y / STEP);
        let (mut i, mut j, mut span) = (gx.floor() as i64, gy.floor() as i64, 1);
        let corner = (i - (i & 1), j - (j & 1));
        if self.is_coarse(corner) {
            (i, j, span) = (corner.0, corner.1, 2);
            gx = (gx - i as f64) / 2.0 + i as f64;
            gy = (gy - j as f64) / 2.0 + j as f64;
        }
        let (fx, fy) = (gx - i as f64, gy - j as f64);
        let (a, b) = (self.lattice(i, j, corner), self.lattice(i + span, j, corner));
        let (c, d) = (self.lattice(i + span, j + span, corner), self.lattice(i, j + span, corner));
        let (h, sx, sy) =
            if fx >= fy { (a + (b - a) * fx + (c - b) * fy, b - a, c - b) } else { (a + (d - a) * fy + (c - d) * fx, c - d, d - a) };
        let run = STEP * span as f64;
        let normal = normalize(v3((-sx / run) as f32, 1.0, (sy / run) as f32));
        (h, normal.y)
    }

    fn is_coarse(&self, corner: (i64, i64)) -> bool {
        if let Some(&known) = self.blocks.lock().unwrap().get(&corner) {
            return known;
        }
        let coarse = !(0..=2).any(|dj| {
            (0..=2).any(|di| {
                let (x, y) = ((corner.0 + di) as f64 * STEP, (corner.1 + dj) as f64 * STEP);
                self.w.fine_ground(x, y)
            })
        });
        self.blocks.lock().unwrap().insert(corner, coarse);
        coarse
    }
}

/// The top of what's drawn at (`x`, `y`) in a tile whose road ribbon is lifted `lift`: the nearest road's ribbon where
/// it covers the ground, else the ground, so people stand on it rather than in it.
pub fn surface(x: f64, y: f64, w: &World, ground: Option<&DrawnGround>, lift: f64) -> f64 {
    let below = ground.map_or_else(|| w.map.height(x, y), |g| g.sample(x, y).0);
    let Some(hit) = w.map.nearest_road(x, y) else { return below };
    let road = &w.map.roads[hit.road];
    // Near a road's end the roads meeting there are drawn under it too, where no junction piece joins them.
    let end = if hit.along_m < 30.0 { Some(&road.from) } else if hit.along_m > road.length_m() - 30.0 { Some(&road.to) } else { None };
    let mut top: Option<f32> = None;
    for r in w.map.roads.iter().filter(|r| r.id == road.id || end.is_some_and(|j| &r.from == j || &r.to == j)) {
        let last = r.samples.len() - 1;
        let i = if r.id == road.id {
            (hit.along_m / SPACING) as usize
        } else {
            (0..=last).min_by(|&a, &b| {
                let d = |k: usize| (r.samples[k].x - x).hypot(r.samples[k].y - y);
                d(a).total_cmp(&d(b))
            }).unwrap_or(0)
        };
        let (cut_from, cut_to) = crate::pieces::trims(w)[r.id];
        let (from, to) = ((i.saturating_sub(2) as f64 * SPACING).max(cut_from), (last.min(i + 3) as f64 * SPACING).min(r.length_m() - cut_to));
        if from >= to {
            continue;
        }
        let mut ribbon = WorldMesh::default();
        crate::road_mesh::span(r, from, to, lift, &crate::pieces::change::by_road(w)[r.id], &mut ribbon);
        if let Some(t) = ribbon.top(x as f32, -y as f32) {
            top = Some(top.map_or(t, |v| v.max(t)));
        }
    }
    // Through a junction the piece is what's drawn.
    for (centre, mesh) in crate::pieces::junction_mesh::meshes(w, lift).iter() {
        if (centre.0 - x).hypot(centre.1 - y) < 80.0 {
            if let Some(t) = mesh.top(x as f32, -y as f32) {
                top = Some(top.map_or(t, |r| r.max(t)));
            }
        }
    }
    world::swift::smax(below, top.map_or(below, |t| t as f64))
}
