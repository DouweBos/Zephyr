//! Ground cover round the camera, a port of Zephyr World's ground_cover.gd: streamed in chunks seeded by their
//! coordinates, so the same every ride. Grass tufts of opaque blades out to 72 m in 16 m chunks, thinning with distance
//! into the ground's paint; shrubs, stones, hedges and the polder's willows and fences out to 260 m; the farms' fences,
//! bales and troughs out to 420 m; woods and lone trees out to 720 m.

mod big;
mod blades;
mod cards;
mod far;
mod leaves;
pub(crate) mod noise;
mod place;
mod props;
pub mod terrain;

use std::collections::HashMap;

use glam::{Vec2, Vec3};
use wgpu::util::DeviceExt;

pub use terrain::Ground;
pub use props::TreeModels;
pub(crate) use place::{Cover, Spot};

use crate::mesh::{GpuMesh, Instance};


pub const CHUNK: f32 = 16.0;
const CARD_RADIUS: f32 = 72.0;
/// Past this the tufts' thinning keeps a third at most: chunks beyond draw only that third.
const CARD_NEAR: f32 = 36.0;
/// Chunks whose middle is further than this draw the lite meshes (half the blades, as single triangles).
const CARD_LITE: f32 = 28.0;
/// Chunks built a frame once the first view is in, nearest first.
const BUILDS_PER_FRAME: usize = 12;

struct TuftMesh {
    vertices: wgpu::Buffer,
    indices: wgpu::Buffer,
    count: u32,
}

/// One kind's tufts in a chunk: all of them, then the third the thinning keeps past CARD_NEAR.
#[derive(Clone, Copy, Default)]
struct Run {
    offset: u64,
    count: u32,
    far_offset: u64,
    far_count: u32,
}

struct TuftChunk {
    buffer: Option<wgpu::Buffer>,
    runs: [Run; blades::KINDS],
    min: [f32; 3],
    max: [f32; 3],
}

/// A layer's chunk of instanced meshes: the props' and trees' models with where they stand.
pub struct PropChunk {
    pub groups: Vec<(props::MeshId, wgpu::Buffer, u32)>,
    /// Zephyr World's own trees, drawn by the dressing.
    pub trees: Vec<crate::dressing::TreeGroup>,
    pub min: [f32; 3],
    pub max: [f32; 3],
}

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
enum Layer {
    Cards,
    Big,
    Far,
    Farm,
}

impl Layer {
    const ALL: [Layer; 4] = [Layer::Cards, Layer::Big, Layer::Far, Layer::Farm];

    fn size(self) -> f32 {
        match self {
            Layer::Cards => CHUNK,
            Layer::Big => big::BIG_CHUNK,
            Layer::Far | Layer::Farm => far::FAR_CHUNK,
        }
    }

    fn radius(self) -> f32 {
        match self {
            Layer::Cards => CARD_RADIUS,
            Layer::Big => big::BIG_RADIUS,
            Layer::Far => far::FAR_RADIUS,
            Layer::Farm => props::FARM_RADIUS,
        }
    }
}

pub struct GroundCover {
    cover: Cover,
    pipeline: wgpu::RenderPipeline,
    leaves: wgpu::RenderPipeline,
    leaf_group: wgpu::BindGroup,
    meshes: Vec<[TuftMesh; 2]>,
    pub props: props::Props,
    tufts: HashMap<(i32, i32), TuftChunk>,
    chunks: HashMap<(Layer, i32, i32), PropChunk>,
    /// Chunks built before all their level 0 ground came in: built again once it has.
    coarse: Vec<(Layer, i32, i32)>,
    queue: Vec<(Layer, i32, i32)>,
    centre: Vec2,
    revision: u64,
}

impl GroundCover {
    pub fn new(
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        world: &wgpu::BindGroupLayout,
        layout: &wgpu::PipelineLayout,
        module: &wgpu::ShaderModule,
        targets: &[Option<wgpu::ColorTargetState>],
    ) -> Self {
        let (leaves, leaf_group) = leaves::pipeline(device, queue, world, module, targets);
        let buffers = [
            Some(wgpu::VertexBufferLayout {
                array_stride: size_of::<blades::BladeVertex>() as u64,
                step_mode: wgpu::VertexStepMode::Vertex,
                attributes: &blades::BladeVertex::ATTRIBUTES,
            }),
            Some(wgpu::VertexBufferLayout {
                array_stride: size_of::<cards::Tuft>() as u64,
                step_mode: wgpu::VertexStepMode::Instance,
                attributes: &cards::Tuft::ATTRIBUTES,
            }),
        ];
        let pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("tufts"),
            layout: Some(layout),
            vertex: wgpu::VertexState { module, entry_point: Some("vs_tuft"), compilation_options: Default::default(), buffers: &buffers },
            primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: crate::targets::DEPTH,
                depth_write_enabled: Some(true),
                depth_compare: Some(wgpu::CompareFunction::Greater),
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            fragment: Some(wgpu::FragmentState { module, entry_point: Some("fs_tuft"), compilation_options: Default::default(), targets }),
            multiview_mask: None,
            cache: None,
        });
        let meshes = (0..blades::KINDS)
            .map(|kind| {
                [false, true].map(|lite| {
                    let b = blades::build(kind, lite);
                    TuftMesh {
                        vertices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                            label: Some("tuft"),
                            contents: bytemuck::cast_slice(&b.vertices),
                            usage: wgpu::BufferUsages::VERTEX,
                        }),
                        indices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                            label: Some("tuft"),
                            contents: bytemuck::cast_slice(&b.indices),
                            usage: wgpu::BufferUsages::INDEX,
                        }),
                        count: b.indices.len() as u32,
                    }
                })
            })
            .collect();
        Self {
            cover: Cover::default(),
            pipeline,
            leaves,
            leaf_group,
            meshes,
            props: props::Props::new(device),
            tufts: HashMap::new(),
            chunks: HashMap::new(),
            coarse: Vec::new(),
            queue: Vec::new(),
            centre: Vec2::splat(f32::INFINITY),
            revision: 0,
        }
    }

    /// Follows the camera: chunks out of reach go, those coming into it are queued nearest first and built a few a
    /// frame, all at once for the first view.
    pub fn update(&mut self, device: &wgpu::Device, ground: &Ground, models: &props::TreeModels, eye: Vec3) {
        let at = Vec2::new(eye.x, eye.z);
        if ground.revision != self.revision {
            self.revision = ground.revision;
            for id in std::mem::take(&mut self.coarse) {
                self.drop_chunk(id);
            }
            self.centre = Vec2::splat(f32::INFINITY);
        }
        if at.distance(self.centre) >= CHUNK {
            self.follow(at);
        }
        let first = self.tufts.is_empty() && self.chunks.is_empty();
        let budget = if first { usize::MAX } else { BUILDS_PER_FRAME };
        for _ in 0..budget.min(self.queue.len()) {
            let id = self.queue.remove(0);
            self.build(device, ground, models, id);
        }
    }

    fn follow(&mut self, at: Vec2) {
        self.centre = at;
        self.queue.clear();
        for layer in Layer::ALL {
            let size = layer.size();
            let (hx, hz) = ((at.x / size).floor() as i32, (at.y / size).floor() as i32);
            let reach = (layer.radius() / size).ceil() as i32;
            let wanted = |x: i32, z: i32| chunk_distance(at, x, z, size) <= layer.radius() + size;
            if layer == Layer::Cards {
                self.tufts.retain(|&(x, z), _| wanted(x, z));
            } else {
                self.chunks.retain(|&(l, x, z), _| l != layer || wanted(x, z));
            }
            for dz in -reach..=reach {
                for dx in -reach..=reach {
                    let (x, z) = (hx + dx, hz + dz);
                    let built = if layer == Layer::Cards { self.tufts.contains_key(&(x, z)) } else { self.chunks.contains_key(&(layer, x, z)) };
                    if wanted(x, z) && !built {
                        self.queue.push((layer, x, z));
                    }
                }
            }
        }
        self.coarse.retain(|&(l, x, z)| chunk_distance(at, x, z, l.size()) <= l.radius() + l.size());
        self.queue.sort_by(|a, b| chunk_distance(at, a.1, a.2, a.0.size()).total_cmp(&chunk_distance(at, b.1, b.2, b.0.size())));
    }

    fn drop_chunk(&mut self, (layer, x, z): (Layer, i32, i32)) {
        if layer == Layer::Cards {
            self.tufts.remove(&(x, z));
        } else {
            self.chunks.remove(&(layer, x, z));
        }
    }

    fn build(&mut self, device: &wgpu::Device, ground: &Ground, models: &props::TreeModels, (layer, x, z): (Layer, i32, i32)) {
        let size = layer.size();
        let origin = Vec2::new(x as f32 * size, z as f32 * size);
        let mut rng = noise::Rng::new(noise::Rng::seed(&[layer as i64, x as i64, z as i64]));
        if !ground.fine(origin, size) {
            self.coarse.push((layer, x, z));
        }
        let near = chunk_distance(self.centre, x, z, size);
        let placed = match layer {
            Layer::Cards => {
                let tufts = self.cover.cards(ground, origin, &mut rng);
                self.tufts.insert((x, z), tuft_chunk(device, origin, tufts));
                return;
            }
            Layer::Big => self.cover.big(ground, origin, &mut rng, near, models),
            Layer::Far => self.cover.far(ground, origin, &mut rng, near, models),
            Layer::Farm => props::farm(&self.cover, ground, origin, far::FAR_CHUNK),
        };
        self.chunks.insert((layer, x, z), prop_chunk(device, origin, size, placed, models.own && layer == Layer::Far));
    }

    /// Draws the shrubs' and hedges' leaf cards, cut out by the leaf picture, then the tufts, in the scene pass.
    pub fn draw(&self, pass: &mut wgpu::RenderPass<'_>, scene: &crate::Scene, eye: Vec3, sees: &dyn Fn([f32; 3], [f32; 3]) -> bool) {
        let mut leaves = Vec::new();
        self.collect(scene, eye, false, true, &mut leaves);
        pass.set_pipeline(&self.leaves);
        pass.set_bind_group(1, &self.leaf_group, &[]);
        for d in leaves.iter().filter(|d| sees(d.min, d.max)) {
            d.issue(pass);
        }
        self.draw_tufts(pass, eye, sees);
    }

    fn draw_tufts(&self, pass: &mut wgpu::RenderPass<'_>, eye: Vec3, sees: &dyn Fn([f32; 3], [f32; 3]) -> bool) {
        pass.set_pipeline(&self.pipeline);
        let stride = size_of::<cards::Tuft>() as u64;
        for (kind, meshes) in self.meshes.iter().enumerate() {
            for (lite, mesh) in meshes.iter().enumerate() {
                pass.set_vertex_buffer(0, mesh.vertices.slice(..));
                pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                for chunk in self.tufts.values() {
                    let Some(buffer) = &chunk.buffer else { continue };
                    let run = chunk.runs[kind];
                    if run.count == 0 || !sees(chunk.min, chunk.max) {
                        continue;
                    }
                    let mid = (Vec3::from(chunk.min) + Vec3::from(chunk.max)) * 0.5;
                    let d = mid.distance(eye);
                    // Godot's visibility ranges: full meshes near, lite meshes on, then only the thinning's third.
                    let (offset, count) = match lite {
                        0 if d < CARD_LITE => (run.offset, run.count),
                        1 if (CARD_LITE..CARD_NEAR + 12.0).contains(&d) => (run.offset, run.count),
                        1 if (CARD_NEAR + 12.0..CARD_RADIUS + CHUNK).contains(&d) => (run.far_offset, run.far_count),
                        _ => continue,
                    };
                    if count == 0 {
                        continue;
                    }
                    pass.set_vertex_buffer(1, buffer.slice(offset..offset + count as u64 * stride));
                    pass.draw_indexed(0..mesh.count, 0, 0..count);
                }
            }
        }
    }

    /// The props' and trees' draws for the scene's material pipelines; for the sun's shadow only the near ones, as
    /// Zephyr World casts them (shrubs to 80 m, trees and the farms to 150 m).
    pub(crate) fn extend_draws<'a>(&'a self, scene: &'a crate::Scene, eye: Vec3, shadow: bool, out: &mut Vec<Draw<'a>>) {
        self.collect(scene, eye, shadow, false, out);
    }

    /// The props' draws: in the scene pass, either the leaf cards (`leaves`) or everything else.
    fn collect<'a>(&'a self, scene: &'a crate::Scene, eye: Vec3, shadow: bool, leaves: bool, out: &mut Vec<Draw<'a>>) {
        let at = Vec2::new(eye.x, eye.z);
        for (&(layer, x, z), chunk) in &self.chunks {
            let d = chunk_distance(at, x, z, layer.size());
            let reach = match (layer, shadow) {
                (Layer::Big, false) => big::BIG_FADE + layer.size(),
                (Layer::Big, true) => BIG_SHADOW_RADIUS,
                (_, true) => TREE_SHADOW_RADIUS,
                _ => f32::MAX,
            };
            if d > reach {
                continue;
            }
            for (id, buffer, count) in &chunk.groups {
                if shadow && *id == props::MeshId::Own(props::WIRE) {
                    continue;
                }
                let parts: &[GpuMesh] = match *id {
                    props::MeshId::Own(i) => self.props.parts(i),
                    props::MeshId::App(k, v) => scene.models.get(&(k, v)).map_or(&[], |m| &m.parts[..]),
                };
                for mesh in parts {
                    let leaf = matches!(id, props::MeshId::Own(_)) && mesh.material == crate::mesh::Material::Foliage;
                    if !shadow && leaf != leaves {
                        continue;
                    }
                    out.push(Draw { mesh, instances: buffer, count: *count, min: chunk.min, max: chunk.max });
                }
            }
        }
    }

    /// The woods' trees for the dressing to draw; for the sun only those within its shadow reach.
    pub fn trees(&self, eye: Vec3, shadow: bool) -> Vec<&crate::dressing::TreeGroup> {
        let at = Vec2::new(eye.x, eye.z);
        self.chunks
            .iter()
            .filter(|((l, x, z), _)| !shadow || chunk_distance(at, *x, *z, l.size()) < TREE_SHADOW_RADIUS)
            .flat_map(|(_, c)| &c.trees)
            .collect()
    }
}

/// One prop mesh to draw with the scene's material pipelines, with its instances and world bounds for culling.
pub(crate) struct Draw<'a> {
    pub mesh: &'a GpuMesh,
    instances: &'a wgpu::Buffer,
    count: u32,
    pub min: [f32; 3],
    pub max: [f32; 3],
}

impl Draw<'_> {
    pub fn issue(&self, pass: &mut wgpu::RenderPass<'_>) {
        pass.set_vertex_buffer(0, self.mesh.vertices.slice(..));
        pass.set_vertex_buffer(1, self.instances.slice(..));
        pass.set_index_buffer(self.mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
        pass.draw_indexed(0..self.mesh.count, 0, 0..self.count);
    }
}

const BIG_SHADOW_RADIUS: f32 = 80.0;
const TREE_SHADOW_RADIUS: f32 = 150.0;

fn chunk_distance(at: Vec2, x: i32, z: i32, size: f32) -> f32 {
    Vec2::new((x as f32 + 0.5) * size, (z as f32 + 0.5) * size).distance(at)
}

fn tuft_chunk(device: &wgpu::Device, origin: Vec2, kinds: [Vec<cards::Tuft>; blades::KINDS]) -> TuftChunk {
    let stride = size_of::<cards::Tuft>() as u64;
    let mut all = Vec::new();
    let mut runs = [Run::default(); blades::KINDS];
    let (mut lo, mut hi) = (f32::MAX, f32::MIN);
    for (kind, tufts) in kinds.iter().enumerate() {
        let far: Vec<_> = tufts.iter().filter(|t| t.custom[2] < 87).copied().collect();
        runs[kind] = Run {
            offset: all.len() as u64 * stride,
            count: tufts.len() as u32,
            far_offset: (all.len() + tufts.len()) as u64 * stride,
            far_count: far.len() as u32,
        };
        for t in tufts {
            lo = lo.min(t.position[1]);
            hi = hi.max(t.position[1] + 1.6 * t.tall);
        }
        all.extend_from_slice(tufts);
        all.extend(far);
    }
    let buffer = (!all.is_empty()).then(|| {
        device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("tufts"),
            contents: bytemuck::cast_slice(&all),
            usage: wgpu::BufferUsages::VERTEX,
        })
    });
    // Blades spread up to double outward and lean over the chunk's edge.
    let pad = 1.5;
    TuftChunk {
        buffer,
        runs,
        min: [origin.x - pad, lo, origin.y - pad],
        max: [origin.x + CHUNK + pad, hi, origin.y + CHUNK + pad],
    }
}

fn prop_chunk(device: &wgpu::Device, origin: Vec2, size: f32, placed: Vec<(props::MeshId, glam::Mat4)>, own: bool) -> PropChunk {
    let mut by: HashMap<props::MeshId, Vec<Instance>> = HashMap::new();
    let mut own_trees: HashMap<(u8, u8), Vec<glam::Mat4>> = HashMap::new();
    let (mut lo, mut hi) = (f32::MAX, f32::MIN);
    for (id, m) in placed {
        if let (true, props::MeshId::App(k, v)) = (own, id) {
            if k <= 2 {
                own_trees.entry((k, v)).or_default().push(m);
                continue;
            }
        }
        lo = lo.min(m.w_axis.y - 2.0);
        hi = hi.max(m.w_axis.y + 30.0 * m.y_axis.length());
        by.entry(id).or_default().push(Instance { model: m.to_cols_array_2d() });
    }
    let groups = by
        .into_iter()
        .map(|(id, list)| {
            let buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("props"),
                contents: bytemuck::cast_slice(&list),
                usage: wgpu::BufferUsages::VERTEX,
            });
            (id, buffer, list.len() as u32)
        })
        .collect();
    // Zephyr World's trees at their own size (ground_cover.gd places its own models unscaled).
    let trees = own_trees.into_iter().map(|((k, v), list)| crate::dressing::trees::group(device, k, v as usize, &list, 1.0, 12.0)).collect();
    let pad = 8.0;
    PropChunk { groups, trees, min: [origin.x - pad, lo, origin.y - pad], max: [origin.x + size + pad, hi, origin.y + size + pad] }
}
