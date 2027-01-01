//! The scene ready for few draw calls: every tile's ground by material, and each model's placements from every tile
//! in one instance buffer. Only what changed is redone when tiles come and go: a coarse tile's ground is trimmed again
//! only when the finer tiles over it change, and a model's buffer only takes in the new tiles' placements.

use std::collections::{HashMap, HashSet};

use wgpu::util::DeviceExt;

use crate::dressing::modelled::Turn;
use crate::mesh::{Instance, Material};
use crate::scene::Scene;

/// One tile surface: its own buffers, or its trimmed index list.
pub struct Item {
    pub vertices: wgpu::Buffer,
    pub indices: wgpu::Buffer,
    pub count: u32,
    pub min: [f32; 3],
    pub max: [f32; 3],
}

pub struct Ground {
    pub material: Material,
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
    /// Which tile group each run copies, to keep the runs of tiles still in.
    sources: Vec<wgpu::Buffer>,
    /// Instances in use past the last run: the buffer's high water mark, and its room.
    end: u32,
    capacity: u32,
    /// Instances in runs of tiles gone.
    dead: u32,
}

#[derive(Default)]
pub struct Batches {
    revision: Option<u64>,
    pub ground: Vec<Ground>,
    pub placed: Vec<Placed>,
    /// The turning parts (windmills' sails, ferris wheels): each model's place in `placed`, where its run starts and
    /// where each of its instances stands and how it turns, moved each frame (`turn`).
    turning: Vec<(usize, u32, Vec<(glam::Mat4, Turn)>)>,
    /// Coarse tiles' trimmed index lists by the surface and the cells hidden, kept while they stay the same.
    trimmed: HashMap<(wgpu::Buffer, Vec<(i32, i32)>), Option<(wgpu::Buffer, u32)>>,
}

const INSTANCE: u64 = size_of::<Instance>() as u64;

impl Batches {
    pub fn update(&mut self, device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, scene: &Scene) {
        if self.revision == Some(scene.revision) {
            return;
        }
        self.revision = Some(scene.revision);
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
        let mut trimmed = HashMap::new();
        let mut by_material: HashMap<Material, Vec<Item>> = HashMap::new();
        for tile in &tiles {
            let level = tile.key.level;
            for (k, s) in tile.surfaces.iter().enumerate() {
                let clip = tile.clips.get(k).filter(|_| level != 0 && level != u8::MAX);
                let hidden: Vec<(i32, i32)> = clip.map_or_else(Vec::new, |c| c.cells_covered.iter().copied().filter(|cell| finest.get(cell).is_some_and(|&f| f < level)).collect());
                let (indices, count) = if hidden.is_empty() {
                    (s.indices.clone(), s.count)
                } else {
                    let key = (s.indices.clone(), hidden);
                    let made = self.trimmed.remove(&key).unwrap_or_else(|| {
                        let kept = clip.and_then(|c| c.kept(|cell| key.1.binary_search(&cell).is_ok()));
                        kept.filter(|i| !i.is_empty()).map(|indices| {
                            let buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                                label: Some("trimmed ground"),
                                contents: bytemuck::cast_slice(&indices),
                                usage: wgpu::BufferUsages::INDEX,
                            });
                            (buffer, indices.len() as u32)
                        })
                    });
                    let Some((buffer, count)) = made.clone() else {
                        trimmed.insert(key, made);
                        continue;
                    };
                    trimmed.insert(key, made);
                    (buffer, count)
                };
                by_material.entry(s.material).or_default().push(Item { vertices: s.vertices.clone(), indices, count, min: s.min, max: s.max });
            }
        }
        self.trimmed = trimmed;
        let mut ground: Vec<Ground> = by_material.into_iter().map(|(material, items)| Ground { material, items }).collect();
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
        let mut old: HashMap<(u8, u8), Placed> = std::mem::take(&mut self.placed).into_iter().map(|p| (p.model, p)).collect();
        let mut placed: Vec<Placed> = by_model
            .into_iter()
            .map(|(model, groups)| match old.remove(&model) {
                Some(p) => p.refill(device, encoder, &groups),
                None => Placed::pack(device, encoder, model, &groups),
            })
            .collect();
        placed.sort_by_key(|p| p.model);
        // Turning instances went in tile by tile, as the tiles list theirs, each tile's at its group's run.
        let mut turning: Vec<(usize, u32, Vec<(glam::Mat4, Turn)>)> = Vec::new();
        for t in &tiles {
            let mut of_tile: HashMap<(u8, u8), Vec<(glam::Mat4, Turn)>> = HashMap::new();
            for &(model, stand, turn) in &t.turning {
                of_tile.entry(model).or_default().push((stand, turn));
            }
            for (model, stands) in of_tile {
                let Some(at) = placed.iter().position(|p| p.model == model) else { continue };
                let Some(group) = t.groups.iter().find(|g| g.model == model) else { continue };
                if let Some(run) = placed[at].sources.iter().position(|b| *b == group.instances) {
                    turning.push((at, placed[at].runs[run].first, stands));
                }
            }
        }
        self.turning = turning;
        self.placed = placed;
    }

    /// Turns the windmills' sails and the ferris wheels to where they are `seconds` in. Copied in the frame's own
    /// encoder, after `update`'s copies, so a frame that rebuilds the runs doesn't show them back at rest.
    pub fn turn(&self, device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, seconds: f32) {
        for (at, first, stands) in &self.turning {
            let turned: Vec<Instance> = stands.iter().map(|(m, turn)| Instance { model: turn.at(*m, seconds).to_cols_array_2d() }).collect();
            let staging = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("turned"),
                contents: bytemuck::cast_slice(&turned),
                usage: wgpu::BufferUsages::COPY_SRC,
            });
            encoder.copy_buffer_to_buffer(&staging, 0, &self.placed[*at].instances, *first as u64 * INSTANCE, (turned.len() as u64) * INSTANCE);
        }
    }
}

type Source<'a> = (&'a wgpu::Buffer, u32, [f32; 3], [f32; 3]);

impl Placed {
    /// Every group copied in afresh, with room to take in a few more tiles.
    fn pack(device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, model: (u8, u8), groups: &[Source]) -> Placed {
        let total: u32 = groups.iter().map(|g| g.1).sum();
        let capacity = (total + total / 2).max(64);
        let instances = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("placed"),
            size: capacity as u64 * INSTANCE,
            usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
            mapped_at_creation: false,
        });
        let mut p = Placed { model, instances, runs: Vec::new(), sources: Vec::new(), end: 0, capacity, dead: 0 };
        for &(buffer, count, min, max) in groups {
            p.append(encoder, buffer, count, min, max);
        }
        p
    }

    fn append(&mut self, encoder: &mut wgpu::CommandEncoder, buffer: &wgpu::Buffer, count: u32, min: [f32; 3], max: [f32; 3]) {
        encoder.copy_buffer_to_buffer(buffer, 0, &self.instances, self.end as u64 * INSTANCE, count as u64 * INSTANCE);
        self.runs.push(Run { first: self.end, count, min, max });
        self.sources.push(buffer.clone());
        self.end += count;
    }

    /// Keeps the runs of groups still in, drops the rest and appends the new ones; packs afresh once more of the
    /// buffer is gone than in use, or grows it (one copy of what's in) when the new ones don't fit.
    fn refill(mut self, device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, groups: &[Source]) -> Placed {
        let wanted: HashSet<&wgpu::Buffer> = groups.iter().map(|g| g.0).collect();
        let mut keep = Vec::with_capacity(self.runs.len());
        let mut sources = Vec::with_capacity(self.runs.len());
        for (run, source) in self.runs.drain(..).zip(self.sources.drain(..)) {
            if wanted.contains(&source) {
                keep.push(run);
                sources.push(source);
            } else {
                self.dead += run.count;
            }
        }
        self.runs = keep;
        self.sources = sources;
        let have: HashSet<wgpu::Buffer> = self.sources.iter().cloned().collect();
        let fresh: Vec<&Source> = groups.iter().filter(|g| !have.contains(g.0)).collect();
        let adding: u32 = fresh.iter().map(|g| g.1).sum();
        let live = self.end - self.dead;
        if self.dead > live.max(64) {
            return Placed::pack(device, encoder, self.model, groups);
        }
        // Bounds follow their groups' (a tile replaced by one with the same buffers keeps them).
        for (run, source) in self.runs.iter_mut().zip(&self.sources) {
            if let Some(g) = groups.iter().find(|g| g.0 == source) {
                (run.min, run.max) = (g.2, g.3);
            }
        }
        if self.end + adding > self.capacity {
            let capacity = ((self.end + adding) * 2).max(64);
            let bigger = device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("placed"),
                size: capacity as u64 * INSTANCE,
                usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
                mapped_at_creation: false,
            });
            encoder.copy_buffer_to_buffer(&self.instances, 0, &bigger, 0, self.end as u64 * INSTANCE);
            self.instances = bigger;
            self.capacity = capacity;
        }
        for &&(buffer, count, min, max) in &fresh {
            self.append(encoder, buffer, count, min, max);
        }
        self
    }
}

/// A surface's index list beside the 256 m cell each triangle's middle lies in.
#[derive(Default)]
pub struct Clip {
    indices: Vec<u32>,
    cells: Vec<(i32, i32)>,
    /// The cells it has triangles in, sorted.
    pub cells_covered: Vec<(i32, i32)>,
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
            .collect::<Vec<_>>();
        let mut cells_covered = cells.clone();
        cells_covered.sort_unstable();
        cells_covered.dedup();
        Clip { indices: mesh.indices.clone(), cells, cells_covered }
    }

    /// The cells it has triangles in.
    pub fn covered(&self) -> Vec<(i32, i32)> {
        self.cells_covered.clone()
    }

    /// The index list without the triangles in `hidden` cells, or None when it hides none.
    pub fn kept(&self, hidden: impl Fn((i32, i32)) -> bool) -> Option<Vec<u32>> {
        if !self.cells.iter().any(|&c| hidden(c)) {
            return None;
        }
        Some(self.indices.chunks_exact(3).zip(&self.cells).filter(|(_, c)| !hidden(**c)).flat_map(|(t, _)| t.iter().copied()).collect())
    }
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
