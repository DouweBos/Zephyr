//! The scene packed for few draw calls: every tile's ground of one material in one vertex and index buffer, and each
//! model's placements from every tile in one instance buffer. Rebuilt by GPU copies when tiles or models change, so a
//! frame binds buffers per material or model, not per tile.

use std::collections::HashMap;

use wgpu::util::DeviceExt;

use crate::dressing::modelled::Turn;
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
    /// The turning parts (windmills' sails, ferris wheels): each model's run in `placed` and where each of its
    /// instances stands and how it turns, moved each frame (`turn`).
    turning: Vec<(usize, Vec<(glam::Mat4, Turn)>)>,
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

        // A coarse tile kept while its finer replacements stream in leaves out the cells they already cover, so the
        // two grounds never overlap and fight for the same pixels.
        let mut finest: HashMap<(i32, i32), u8> = HashMap::new();
        for tile in tiles.iter().filter(|t| t.key.level != u8::MAX) {
            for &cell in &tile.cover {
                let f = finest.entry(cell).or_insert(tile.key.level);
                *f = (*f).min(tile.key.level);
            }
        }
        let mut trimmed: Vec<Option<(wgpu::Buffer, u32)>> = Vec::new();
        let mut surfaces: Vec<(&GpuMesh, usize)> = Vec::new();
        for tile in &tiles {
            for (k, s) in tile.surfaces.iter().enumerate() {
                let level = tile.key.level;
                let kept = tile.clips.get(k).filter(|_| level != 0 && level != u8::MAX).and_then(|c| c.kept(|cell| finest.get(&cell).is_some_and(|&f| f < level)));
                match kept {
                    Some(indices) if indices.is_empty() => continue,
                    Some(indices) => {
                        let buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                            label: Some("trimmed ground"),
                            contents: bytemuck::cast_slice(&indices),
                            usage: wgpu::BufferUsages::INDEX | wgpu::BufferUsages::COPY_SRC,
                        });
                        trimmed.push(Some((buffer, indices.len() as u32)));
                    }
                    None => trimmed.push(None),
                }
                surfaces.push((s, trimmed.len() - 1));
            }
        }
        let mut by_material: HashMap<Material, Vec<(&GpuMesh, Option<&(wgpu::Buffer, u32)>)>> = HashMap::new();
        for &(s, t) in &surfaces {
            by_material.entry(s.material).or_default().push((s, trimmed[t].as_ref()));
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
                if let Some(model) = scene.models.get(&g.model) {
                    // And as far as its placements reach past the ground: a pier, a cable or a house on the edge,
                    // culled with its tile's ground, would blink out while still in view.
                    let (lo, hi) = crate::census::reach(&g.spots, crate::census::extent(&model.parts) * 0.5);
                    let (lo, hi) = (lo.min(min.into()).to_array(), hi.max(max.into()).to_array());
                    by_model.entry(g.model).or_default().push((&g.instances, g.count, lo, hi));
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
        // Turning instances went in tile by tile, as the tiles list theirs.
        let mut turning: HashMap<(u8, u8), Vec<(glam::Mat4, Turn)>> = HashMap::new();
        for t in &tiles {
            for &(model, stand, turn) in &t.turning {
                turning.entry(model).or_default().push((stand, turn));
            }
        }
        self.turning = turning.into_iter().filter_map(|(model, stands)| placed.iter().position(|p| p.model == model).map(|i| (i, stands))).collect();
        self.placed = placed;
    }

    /// Turns the windmills' sails and the ferris wheels to where they are `seconds` in. Copied in the frame's own
    /// encoder, after `update`'s copies, so a frame that rebuilds the runs doesn't show them back at rest.
    pub fn turn(&self, device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, seconds: f32) {
        for (at, stands) in &self.turning {
            let turned: Vec<Instance> = stands.iter().map(|(m, turn)| Instance { model: turn.at(*m, seconds).to_cols_array_2d() }).collect();
            let staging = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("turned"),
                contents: bytemuck::cast_slice(&turned),
                usage: wgpu::BufferUsages::COPY_SRC,
            });
            encoder.copy_buffer_to_buffer(&staging, 0, &self.placed[*at].instances, 0, (turned.len() as u64) * INSTANCE);
        }
    }
}

/// A surface's index list beside the 256 m cell each triangle's middle lies in.
#[derive(Default)]
pub struct Clip {
    indices: Vec<u32>,
    cells: Vec<(i32, i32)>,
}

/// The side of the cells a coarse tile is trimmed by: level 0 and 1 tiles' size, on which coarser tiles' cells line up.
const CELL_M: f32 = 256.0;

impl Clip {
    pub fn of(mesh: &zwl::Mesh) -> Self {
        let cells = mesh
            .indices
            .chunks_exact(3)
            .map(|t| {
                let p = |i: u32| mesh.positions.get(i as usize).copied().unwrap_or_default();
                let (a, b, c) = (p(t[0]), p(t[1]), p(t[2]));
                let (x, z) = ((a[0] + b[0] + c[0]) / 3.0, (a[2] + b[2] + c[2]) / 3.0);
                ((x / CELL_M).floor() as i32, (-z / CELL_M).floor() as i32)
            })
            .collect();
        Clip { indices: mesh.indices.clone(), cells }
    }

    /// The cells it has triangles in.
    pub fn covered(&self) -> Vec<(i32, i32)> {
        let mut cells = self.cells.clone();
        cells.sort_unstable();
        cells.dedup();
        cells
    }

    /// The index list without the triangles in `hidden` cells, or None when it hides none.
    pub fn kept(&self, hidden: impl Fn((i32, i32)) -> bool) -> Option<Vec<u32>> {
        if !self.cells.iter().any(|&c| hidden(c)) {
            return None;
        }
        Some(self.indices.chunks_exact(3).zip(&self.cells).filter(|(_, c)| !hidden(**c)).flat_map(|(t, _)| t.iter().copied()).collect())
    }
}

fn pack_ground(device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, material: Material, meshes: &[(&GpuMesh, Option<&(wgpu::Buffer, u32)>)]) -> Ground {
    let vertex_bytes: u64 = meshes.iter().map(|(m, _)| m.vertices.size()).sum();
    let index_bytes: u64 = meshes.iter().map(|(m, t)| t.map_or(m.indices.size(), |t| t.0.size())).sum();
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
        .map(|(m, trimmed)| {
            let (source, count) = trimmed.map_or((&m.indices, m.count), |t| (&t.0, t.1));
            encoder.copy_buffer_to_buffer(&m.vertices, 0, &vertices, v, m.vertices.size());
            encoder.copy_buffer_to_buffer(source, 0, &indices, i, source.size());
            let item = Item { first: (i / 4) as u32, count, base_vertex: (v / VERTEX) as i32, min: m.min, max: m.max };
            v += m.vertices.size();
            i += source.size();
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

    #[test]
    fn a_coarse_tile_leaves_out_the_cells_finer_tiles_cover() {
        // Two 64 m quads of a level 2 tile, one in the cell at map (0, 0), one in the cell east of it.
        let quad = |x: f32| [[x, 0.0, -10.0], [x + 64.0, 0.0, -10.0], [x + 64.0, 0.0, -74.0], [x, 0.0, -74.0]];
        let positions: Vec<[f32; 3]> = quad(10.0).into_iter().chain(quad(300.0)).collect();
        let indices = vec![0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7];
        let mesh = zwl::Mesh { normals: vec![[0.0, 1.0, 0.0]; 8], uvs: vec![], positions, indices };
        let clip = Clip::of(&mesh);
        assert_eq!(clip.covered(), [(0, 0), (1, 0)]);
        assert_eq!(clip.kept(|_| false), None, "nothing finer in: drawn whole");
        assert_eq!(clip.kept(|c| c == (0, 0)), Some(vec![4, 5, 6, 4, 6, 7]));
        assert_eq!(clip.kept(|_| true), Some(vec![]));
    }
}
