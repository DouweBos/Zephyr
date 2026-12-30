//! The scene packed for few draw calls: every tile's ground of one material in one vertex and index buffer, and each
//! model's placements from every tile in one instance buffer. Rebuilt by GPU copies when tiles or models change, so a
//! frame binds buffers per material or model, not per tile.

use std::collections::HashMap;

use crate::dressing::modelled::{sails_turn, SAILS};
use crate::mesh::{GpuMesh, Instance, Material, Vertex};
use crate::scene::Scene;

/// One tile surface inside its material's buffers.
pub struct Item {
    pub first: u32,
    pub count: u32,
    pub base_vertex: i32,
    pub min: [f32; 3],
    pub max: [f32; 3],
}

pub struct Ground {
    pub material: Material,
    pub vertices: wgpu::Buffer,
    pub indices: wgpu::Buffer,
    pub items: Vec<Item>,
}

/// One tile's placements of a model, as a range of its instance buffer.
pub struct Run {
    pub first: u32,
    pub count: u32,
    pub min: [f32; 3],
    pub max: [f32; 3],
}

pub struct Placed {
    pub model: (u8, u8),
    pub instances: wgpu::Buffer,
    pub runs: Vec<Run>,
}

#[derive(Default)]
pub struct Batches {
    revision: Option<u64>,
    /// Whether draws can offset their indices by a base vertex (not on WebGL2).
    pub base_vertex: bool,
    pub ground: Vec<Ground>,
    pub placed: Vec<Placed>,
    /// The windmills' sails: their run in `placed` and where each stands, turned each frame (`turn`).
    turning: Option<(usize, Vec<glam::Mat4>)>,
}

const VERTEX: u64 = size_of::<Vertex>() as u64;
const INSTANCE: u64 = size_of::<Instance>() as u64;

impl Batches {
    pub fn update(&mut self, device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, scene: &Scene) {
        if self.revision == Some(scene.revision) {
            return;
        }
        self.revision = Some(scene.revision);
        self.base_vertex = device.adapter_info().backend != wgpu::Backend::Gl;
        // Finer tiles first, so near ground hides what's under it before the coarse tiles' fragments run, and a coarse
        // tile kept while its replacements stream in loses depth ties to them; neighbours together so runs merge.
        let mut tiles: Vec<_> = scene.tiles.values().collect();
        tiles.sort_by_key(|t| (t.key.level, t.key.y, t.key.x));

        let mut by_material: HashMap<Material, Vec<&GpuMesh>> = HashMap::new();
        for tile in &tiles {
            for s in &tile.surfaces {
                by_material.entry(s.material).or_default().push(s);
            }
        }
        let mut ground: Vec<Ground> = by_material.into_iter().map(|(m, meshes)| pack_ground(device, encoder, m, &meshes)).collect();
        ground.sort_by_key(|g| g.material);
        self.ground = ground;

        let mut by_model: HashMap<(u8, u8), Vec<(&wgpu::Buffer, u32, [f32; 3], [f32; 3])>> = HashMap::new();
        for tile in &tiles {
            let (mut min, mut max) = ([f32::MAX; 3], [f32::MIN; 3]);
            for s in &tile.surfaces {
                for i in 0..3 {
                    min[i] = min[i].min(s.min[i]);
                    max[i] = max[i].max(s.max[i]);
                }
            }
            // Scenery stands on the tile's ground, up to a lighthouse's height above it.
            max[1] += 60.0;
            for g in &tile.groups {
                if scene.models.contains_key(&g.model) {
                    by_model.entry(g.model).or_default().push((&g.instances, g.count, min, max));
                }
            }
        }
        let mut placed: Vec<Placed> = by_model
            .into_iter()
            .map(|(model, groups)| {
                let total: u64 = groups.iter().map(|g| g.1 as u64).sum();
                let instances = device.create_buffer(&wgpu::BufferDescriptor {
                    label: Some("placed"),
                    size: total.max(1) * INSTANCE,
                    usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST,
                    mapped_at_creation: false,
                });
                let mut runs = Vec::with_capacity(groups.len());
                let mut at = 0u32;
                for (buffer, count, min, max) in groups {
                    encoder.copy_buffer_to_buffer(buffer, 0, &instances, at as u64 * INSTANCE, count as u64 * INSTANCE);
                    runs.push(Run { first: at, count, min, max });
                    at += count;
                }
                Placed { model, instances, runs }
            })
            .collect();
        placed.sort_by_key(|p| p.model);
        // The sails' instances went in tile by tile, as the tiles list theirs.
        self.turning = placed.iter().position(|p| p.model == SAILS).map(|i| (i, tiles.iter().flat_map(|t| t.turning.iter().copied()).collect()));
        self.placed = placed;
    }

    /// Turns the windmills' sails about their hubs to where they are `seconds` in.
    pub fn turn(&self, queue: &wgpu::Queue, seconds: f32) {
        let Some((at, stands)) = &self.turning else { return };
        let spin = sails_turn(seconds);
        let turned: Vec<Instance> = stands.iter().map(|m| Instance { model: (*m * spin).to_cols_array_2d() }).collect();
        queue.write_buffer(&self.placed[*at].instances, 0, bytemuck::cast_slice(&turned));
    }
}

fn pack_ground(device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, material: Material, meshes: &[&GpuMesh]) -> Ground {
    let vertex_bytes: u64 = meshes.iter().map(|m| m.vertices.size()).sum();
    let index_bytes: u64 = meshes.iter().map(|m| m.indices.size()).sum();
    let buffer = |label, size: u64, usage| {
        device.create_buffer(&wgpu::BufferDescriptor {
            label: Some(label),
            size: size.max(4),
            usage: usage | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        })
    };
    let vertices = buffer("ground vertices", vertex_bytes, wgpu::BufferUsages::VERTEX);
    let indices = buffer("ground indices", index_bytes, wgpu::BufferUsages::INDEX);
    let (mut v, mut i) = (0u64, 0u64);
    let items = meshes
        .iter()
        .map(|m| {
            encoder.copy_buffer_to_buffer(&m.vertices, 0, &vertices, v, m.vertices.size());
            encoder.copy_buffer_to_buffer(&m.indices, 0, &indices, i, m.indices.size());
            let item = Item { first: (i / 4) as u32, count: m.count, base_vertex: (v / VERTEX) as i32, min: m.min, max: m.max };
            v += m.vertices.size();
            i += m.indices.size();
            item
        })
        .collect();
    Ground { material, vertices, indices, items }
}

/// Merges back-to-back visible runs into one instanced draw each.
pub fn visible_runs(runs: &[Run], sees: impl Fn(&Run) -> bool, mut draw: impl FnMut(u32, u32)) {
    let mut open: Option<(u32, u32)> = None;
    for r in runs.iter().filter(|r| sees(r)) {
        open = match open {
            Some((first, end)) if end == r.first => Some((first, r.first + r.count)),
            Some((first, end)) => {
                draw(first, end);
                Some((r.first, r.first + r.count))
            }
            None => Some((r.first, r.first + r.count)),
        };
    }
    if let Some((first, end)) = open {
        draw(first, end);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(first: u32, count: u32, visible: bool) -> Run {
        let v = if visible { 0.0 } else { 1.0 };
        Run { first, count, min: [v; 3], max: [v; 3] }
    }

    #[test]
    fn neighbouring_visible_runs_draw_together() {
        let runs = [run(0, 3, true), run(3, 2, true), run(5, 4, false), run(9, 1, true)];
        let mut draws = Vec::new();
        visible_runs(&runs, |r| r.min[0] == 0.0, |a, b| draws.push((a, b)));
        assert_eq!(draws, [(0, 5), (9, 10)]);
    }
}
