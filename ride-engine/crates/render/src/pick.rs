//! What the island editor needs from the scene: what's under a ray (a placed model, the ground, a road) and lines
//! drawn over the frame for its selection and gizmo. Picking is a CPU ray test on demand, so it costs nothing idle.

use std::collections::HashMap;

use glam::{Mat4, Vec3};

use crate::Scene;

/// The editor's share of the scene: every tile's placements as they arrived (trees and life included, before the
/// dressing takes them), and the lines to draw over the frame.
#[derive(Default)]
pub struct EditorLayer {
    /// Off in a ride: placements are kept for picking only once the editor turns this on.
    pub enabled: bool,
    pub placed: HashMap<zwl::TileKey, Vec<(u8, u8, Mat4)>>,
    /// Pairs of points, world space, each with an RGBA colour; drawn on top of everything.
    pub lines: Vec<LineVertex>,
    /// Bumped when `lines` change, so the renderer uploads them once.
    pub revision: u64,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, bytemuck::Pod, bytemuck::Zeroable)]
pub struct LineVertex {
    pub position: [f32; 3],
    pub color: [f32; 4],
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Hit {
    /// A placed model: its tile, its index among the tile's placements, kind and variant, where it stands, its box
    /// in its own space, and where the ray met the box.
    Instance { tile: zwl::TileKey, index: usize, kind: u8, variant: u8, transform: Mat4, min: Vec3, max: Vec3, point: Vec3 },
    /// The ground (or the sea where no tile is in), and whether a road covers it there.
    Ground { point: Vec3, road: bool },
}

impl Hit {
    pub fn point(&self) -> Vec3 {
        match self {
            Hit::Instance { point, .. } | Hit::Ground { point, .. } => *point,
        }
    }
}

/// Kinds the life draws as lanes and flocks, not models: never picked.
const UNPICKABLE: [u8; 2] = [53, 54];

impl EditorLayer {
    pub fn add_tile(&mut self, t: &zwl::Tile) {
        if !self.enabled {
            return;
        }
        let list = t.instances.iter().map(|i| (i.kind, i.variant, Mat4::from_cols_array_2d(&i.transform.to_cols()))).collect();
        self.placed.insert(t.key, list);
    }

    pub fn remove_tile(&mut self, key: zwl::TileKey) {
        self.placed.remove(&key);
    }

    pub fn set_lines(&mut self, lines: Vec<LineVertex>) {
        self.lines = lines;
        self.revision += 1;
    }
}

/// A model's box in its own space: its drawn parts' bounds, or a guess by kind for those the dressing draws (trees, life).
pub fn bounds(scene: &Scene, kind: u8, variant: u8) -> (Vec3, Vec3) {
    if let Some(m) = scene.models.get(&(kind, variant)).filter(|m| !m.parts.is_empty()) {
        let min = m.parts.iter().fold(Vec3::splat(f32::MAX), |a, p| a.min(Vec3::from(p.min)));
        let max = m.parts.iter().fold(Vec3::splat(f32::MIN), |a, p| a.max(Vec3::from(p.max)));
        return (min, max);
    }
    let (half, height) = match kind {
        0 => (3.0, 9.0),
        1 => (1.2, 1.6),
        2 => (2.5, 11.0),
        3 => (1.5, 14.0),
        4 => (1.8, 1.4),
        35 => (0.6, 0.6),
        38 | 44 => (1.2, 1.6),
        39 => (0.8, 1.0),
        _ => (1.0, 2.0),
    };
    (Vec3::new(-half, 0.0, -half), Vec3::new(half, height, half))
}

/// Where the ray `origin + t * dir` (t ≥ 0) enters the box, if it does.
pub fn ray_box(origin: Vec3, dir: Vec3, min: Vec3, max: Vec3) -> Option<f32> {
    let inv = dir.recip();
    let (a, b) = ((min - origin) * inv, (max - origin) * inv);
    let (near, far) = (a.min(b).max_element(), a.max(b).min_element());
    (far >= near.max(0.0)).then_some(near.max(0.0))
}

impl Scene {
    /// What the ray from `origin` along `dir` (world space) meets first: a placed model, else the ground or sea.
    pub fn pick(&self, origin: Vec3, dir: Vec3) -> Option<Hit> {
        let dir = dir.normalize_or_zero();
        if dir == Vec3::ZERO {
            return None;
        }
        let ground = self.pick_ground(origin, dir);
        let limit = ground.map_or(f32::MAX, |p| p.distance(origin) + 0.5);
        let mut best: Option<(f32, Hit)> = None;
        for (key, list) in &self.editor.placed {
            for (index, &(kind, variant, transform)) in list.iter().enumerate() {
                if UNPICKABLE.contains(&kind) {
                    continue;
                }
                let (min, max) = bounds(self, kind, variant);
                let inverse = transform.inverse();
                let (o, d) = (inverse.transform_point3(origin), inverse.transform_vector3(dir));
                let Some(t) = ray_box(o, d, min, max) else { continue };
                if t < limit && best.as_ref().is_none_or(|(b, _)| t < *b) {
                    let point = origin + dir * t;
                    best = Some((t, Hit::Instance { tile: *key, index, kind, variant, transform, min, max, point }));
                }
            }
        }
        best.map(|(_, h)| h).or_else(|| ground.map(|point| Hit::Ground { point, road: self.ground.on_road(point.x, point.z, 0.0, false) }))
    }

    /// Where the ray meets the streamed-in ground, marched then bisected; the sea's plane where there's no tile.
    pub fn pick_ground(&self, origin: Vec3, dir: Vec3) -> Option<Vec3> {
        let height = |p: Vec3| self.ground.sample(p.x, p.z).map_or(self.sea_level, |s| s.height.max(self.sea_level));
        let above = |t: f32| {
            let p = origin + dir * t;
            p.y - height(p)
        };
        if above(0.0) < 0.0 {
            return None;
        }
        let (mut t, mut last) = (0.0f32, 0.0f32);
        while t < 40_000.0 {
            let step = (t * 0.004).max(0.5);
            t += step;
            if above(t) <= 0.0 {
                let (mut lo, mut hi) = (last, t);
                for _ in 0..24 {
                    let mid = (lo + hi) * 0.5;
                    if above(mid) > 0.0 { lo = mid } else { hi = mid }
                }
                return Some(origin + dir * hi);
            }
            last = t;
            if dir.y >= 0.0 && origin.y + dir.y * t > 9_000.0 {
                return None;
            }
        }
        None
    }

    /// The placement of `kind` and `variant` standing nearest world point `x`, `z` within `reach` metres.
    pub fn find_placed(&self, kind: u8, variant: u8, x: f32, z: f32, reach: f32) -> Option<(zwl::TileKey, usize, Mat4)> {
        let mut best: Option<(f32, (zwl::TileKey, usize, Mat4))> = None;
        for (key, list) in &self.editor.placed {
            for (index, &(k, v, m)) in list.iter().enumerate() {
                if (k, v) != (kind, variant) {
                    continue;
                }
                let d = (m.w_axis.x - x).hypot(m.w_axis.z - z);
                // A finer tile's copy wins over a coarser one's at the same spot.
                let d = d + key.level as f32 * 0.01;
                if d <= reach && best.as_ref().is_none_or(|(b, _)| d < *b) {
                    best = Some((d, (*key, index, m)));
                }
            }
        }
        best.map(|(_, b)| b)
    }
}

/// The twelve edges of a placed model's box, as line pairs in `color`.
pub fn box_lines(transform: Mat4, min: Vec3, max: Vec3, color: [f32; 4]) -> Vec<LineVertex> {
    let corner = |i: usize| {
        let p = Vec3::new(if i & 1 == 0 { min.x } else { max.x }, if i & 2 == 0 { min.y } else { max.y }, if i & 4 == 0 { min.z } else { max.z });
        transform.transform_point3(p)
    };
    let mut out = Vec::with_capacity(24);
    for i in 0..8usize {
        for bit in [1usize, 2, 4] {
            if i & bit == 0 {
                out.push(LineVertex { position: corner(i).to_array(), color });
                out.push(LineVertex { position: corner(i | bit).to_array(), color });
            }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A level 0 tile at the origin with flat ground `height` up and a 2 m box's worth of placements.
    fn tile(height: f32, instances: Vec<zwl::Instance>) -> zwl::Tile {
        let (cells, size) = (crate::ground::terrain::CELLS[0], 256.0f32);
        let n = cells + 1;
        let mut positions: Vec<[f32; 3]> = (0..n * n).map(|k| [(k % n) as f32 * size / cells as f32, height, -((k / n) as f32) * size / cells as f32]).collect();
        positions.extend(std::iter::repeat_n([0.0, height - 2.0, 0.0], (n + 2) * (n + 2) - 4 - n * n));
        let count = positions.len();
        let terrain = zwl::Mesh { positions, normals: vec![[0.0, 1.0, 0.0]; count], uvs: vec![[0.0, 0.0]; count], indices: vec![] };
        let empty = zwl::Mesh { positions: vec![], normals: vec![], uvs: vec![], indices: vec![] };
        zwl::Tile { key: zwl::TileKey { level: 0, x: 0, y: 0 }, terrain, road: empty.clone(), water: empty, instances }
    }

    fn standing(kind: u8, x: f32, y: f32, z: f32) -> zwl::Instance {
        zwl::Instance { kind, variant: 0, transform: zwl::Transform { basis: [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]], origin: [x, y, z] } }
    }

    fn scene(instances: Vec<zwl::Instance>) -> Scene {
        let mut s = Scene::default();
        s.editor.enabled = true;
        let t = tile(10.0, instances);
        s.ground.add_tile(&t);
        s.editor.add_tile(&t);
        s
    }

    #[test]
    fn a_ray_at_a_placed_model_picks_it() {
        let s = scene(vec![standing(5, 100.0, 10.0, -100.0), standing(5, 140.0, 10.0, -100.0)]);
        let eye = Vec3::new(140.0, 40.0, -40.0);
        let Some(Hit::Instance { index, kind, tile, point, .. }) = s.pick(eye, Vec3::new(140.0, 11.0, -100.0) - eye) else { panic!("no instance") };
        assert_eq!((index, kind, tile.level), (1, 5, 0));
        assert!((point.x - 140.0).abs() < 1.5 && point.z > -100.0, "{point}");
    }

    #[test]
    fn a_ray_past_every_model_finds_the_ground() {
        let s = scene(vec![standing(5, 100.0, 10.0, -100.0)]);
        let eye = Vec3::new(60.0, 50.0, -30.0);
        let target = Vec3::new(60.0, 10.0, -70.0);
        let Some(Hit::Ground { point, road }) = s.pick(eye, target - eye) else { panic!("no ground") };
        assert!(point.distance(target) < 0.05, "{point}");
        assert!(!road);
    }

    #[test]
    fn a_model_behind_a_hill_is_not_picked_through_it() {
        let mut s = scene(vec![]);
        s.editor.placed.insert(zwl::TileKey { level: 0, x: 0, y: 0 }, vec![(5, 0, Mat4::from_translation(Vec3::new(100.0, -30.0, -100.0)))]);
        let eye = Vec3::new(100.0, 40.0, -10.0);
        assert!(matches!(s.pick(eye, Vec3::new(100.0, -29.0, -100.0) - eye), Some(Hit::Ground { .. })));
    }

    #[test]
    fn a_placement_is_found_again_by_where_it_stands() {
        let s = scene(vec![standing(0, 30.0, 10.0, -30.0), standing(5, 31.0, 10.0, -30.0)]);
        let (_, index, _) = s.find_placed(5, 0, 31.4, -30.2, 2.0).expect("found");
        assert_eq!(index, 1);
        assert!(s.find_placed(5, 0, 60.0, -30.0, 2.0).is_none());
    }

    #[test]
    fn placements_are_kept_only_for_the_editor() {
        let mut s = Scene::default();
        s.editor.add_tile(&tile(0.0, vec![standing(5, 1.0, 0.0, -1.0)]));
        assert!(s.editor.placed.is_empty());
    }
}
