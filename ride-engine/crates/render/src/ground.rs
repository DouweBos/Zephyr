//! Ground cover round the camera, a port of Zephyr World's ground_cover.gd: streamed in chunks seeded by their
//! coordinates, so the same every ride. Grass tufts of opaque blades out to 72 m in 16 m chunks, thinning with distance
//! into the ground's paint; vine rows out to 225 m; shrubs, stones, hedges and the polder's willows and fences, and the
//! farms' fences, bales and troughs, out to 500 m, whole from 400 m in; woods and lone trees out to 720 m.

mod big;
mod blades;
mod cards;
pub(crate) mod far;
mod leaves;
pub(crate) mod noise;
mod place;
mod props;
mod schedule;
#[cfg(test)]
mod sweeps;
pub mod terrain;

use std::collections::HashMap;

use glam::{Vec2, Vec3};
use wgpu::util::DeviceExt;

pub use terrain::Ground;
pub use props::TreeModels;
pub(crate) use place::{Cover, Spot};

use crate::mesh::{GpuMesh, Instance};


pub const CHUNK: f32 = 16.0;
pub(crate) const CARD_RADIUS: f32 = 72.0;
/// Past this the tufts' thinning keeps a third at most: chunks beyond draw only that third.
const CARD_NEAR: f32 = 36.0;
/// Chunks whose middle is further than this draw the lite meshes (half the blades, as single triangles).
const CARD_LITE: f32 = 28.0;
/// Chunks built a frame once the first view is in, nearest first.
const BUILDS_PER_FRAME: usize = 12;
/// And no more once this much of the frame has gone on them.
#[cfg(not(target_arch = "wasm32"))]
const BUILD_TIME: std::time::Duration = std::time::Duration::from_millis(3);
/// A camera moving further than this in a frame has cut, metres.
const CUT_M: f32 = 500.0;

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
    /// Each group's placements' origins and scales, for the census (`census`).
    pub spots: Vec<Vec<[f32; 4]>>,
}

use schedule::{chunk_distance, Layer, Schedule};

pub struct GroundCover {
    cover: Cover,
    pipeline: wgpu::RenderPipeline,
    leaves: wgpu::RenderPipeline,
    leaf_group: wgpu::BindGroup,
    meshes: Vec<[TuftMesh; 2]>,
    pub props: props::Props,
    tufts: HashMap<(i32, i32), TuftChunk>,
    chunks: HashMap<(Layer, i32, i32), PropChunk>,
    schedule: Schedule,
    /// Where the camera was last frame.
    eye: Option<Vec2>,
    /// Chunks out of reach, freed a few a frame.
    retired: crate::retire::Retired<(Option<TuftChunk>, Option<PropChunk>)>,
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
            schedule: Schedule::default(),
            eye: None,
            retired: Default::default(),
        }
    }

    /// Follows the camera, and `beyond` a gate's far side it nears: chunks out of reach go, those coming into it, on
    /// finer ground or due their near detail are built a few a frame nearest first (all at once for the first view),
    /// each drawn as it was until rebuilt.
    pub fn update(&mut self, device: &wgpu::Device, ground: &Ground, models: &props::TreeModels, eye: Vec3, beyond: Option<Vec2>) {
        let first = self.schedule.is_empty();
        let at = Vec2::new(eye.x, eye.z);
        // The frame a camera cuts through a gate builds nothing: its far side was built on the way, and the cut's
        // own frame has the dropped tiles' work to do.
        let cut = !first && self.eye.is_some_and(|e| e.distance(at) > CUT_M);
        self.eye = Some(at);
        let grade = |(l, x, z): (Layer, i32, i32)| ground.grade(Vec2::new(x as f32, z as f32) * l.size(), l.size());
        for id in self.schedule.update(at, beyond, ground.revision, grade) {
            self.drop_chunk(id);
        }
        self.retired.tidy();
        let budget = if first { usize::MAX } else if cut { 0 } else { BUILDS_PER_FRAME };
        #[cfg(not(target_arch = "wasm32"))]
        let started = std::time::Instant::now();
        for _ in 0..budget {
            // A cut to a far camera (the drone) wants dozens at once: they spread over frames rather than stall one.
            #[cfg(not(target_arch = "wasm32"))]
            if !first && started.elapsed() > BUILD_TIME {
                break;
            }
            let Some(id) = self.schedule.next() else { break };
            crate::stats::lap(["c.cards", "c.big", "c.vines", "c.far", "c.farm"][id.0 as usize]);
            self.build(device, ground, models, id);
            crate::stats::lap("cover");
        }
    }

    /// The draw distance's share of full, from the next update: the cover's reach and grow-in shorten with it.
    pub fn set_draw_distance(&mut self, scale: f32) {
        self.schedule.set_scale(scale);
    }

    fn drop_chunk(&mut self, (layer, x, z): (Layer, i32, i32)) {
        let chunk = if layer == Layer::Cards { (self.tufts.remove(&(x, z)), None) } else { (None, self.chunks.remove(&(layer, x, z))) };
        self.retired.push(chunk);
    }

    fn build(&mut self, device: &wgpu::Device, ground: &Ground, models: &props::TreeModels, id: (Layer, i32, i32)) {
        let (layer, x, z) = id;
        let size = layer.size();
        let origin = Vec2::new(x as f32 * size, z as f32 * size);
        let mut rng = noise::Rng::new(noise::Rng::seed(&[layer as i64, x as i64, z as i64]));
        let detailed = self.schedule.detailed(id);
        self.schedule.built(id, ground.grade(origin, size), detailed);
        let placed = match layer {
            Layer::Cards => {
                let tufts = self.cover.cards(ground, origin, &mut rng);
                self.tufts.insert((x, z), tuft_chunk(device, origin, tufts));
                return;
            }
            Layer::Big => self.cover.big(ground, origin, &mut rng, detailed, models),
            Layer::Vines => self.cover.vines(ground, origin),
            Layer::Far => self.cover.far(ground, origin, &mut rng, detailed, models),
            Layer::Farm => props::farm(&self.cover, ground, origin, far::FAR_CHUNK, models),
        };
        let gone = self.schedule.gone(layer);
        self.chunks.insert((layer, x, z), prop_chunk(device, origin, size, placed, models.own && matches!(layer, Layer::Far | Layer::Farm), gone));
    }

    /// Draws the shrubs' and hedges' leaf cards, cut out by the leaf picture, then the tufts, in the scene pass.
    pub fn draw(&self, pass: &mut wgpu::RenderPass<'_>, scene: &crate::Scene, eye: Vec3, sees: &dyn Fn([f32; 3], [f32; 3]) -> bool) {
        let mut leaves = Vec::new();
        self.collect(scene, eye, false, true, &mut leaves);
        pass.set_pipeline(&self.leaves);
        pass.set_bind_group(1, &self.leaf_group, &[]);
        leaves.sort_by_key(|d| d.order());
        let mut binds = crate::binds::Binds::default();
        for d in leaves.iter().filter(|d| sees(d.min, d.max)) {
            d.issue(pass, &mut binds);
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
                    crate::stats::count(mesh.count, count);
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
                (Layer::Big, false) => big::BIG_REACH * self.schedule.scale(),
                (Layer::Vines, false) => big::VINE_REACH * self.schedule.scale(),
                (Layer::Big | Layer::Vines, true) => BIG_SHADOW_RADIUS,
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

    /// The cover's placements the scene pass draws from `at`, for the census.
    pub(crate) fn census(&self, scene: &crate::Scene, at: Vec2, out: &mut dyn FnMut(crate::census::Seen)) {
        use crate::census::{Seen, Source};
        for (&(layer, x, z), chunk) in &self.chunks {
            let reach = match layer {
                Layer::Big => big::BIG_REACH * self.schedule.scale(),
                Layer::Vines => big::VINE_REACH * self.schedule.scale(),
                _ => f32::MAX,
            };
            if chunk_distance(at, x, z, layer.size()) > reach {
                continue;
            }
            let source = if matches!(layer, Layer::Big | Layer::Vines) { Source::CoverBig } else { Source::CoverFar };
            for ((id, _, _), spots) in chunk.groups.iter().zip(&chunk.spots) {
                let (model, size) = match *id {
                    props::MeshId::Own(i) => ((255, i as u8), crate::census::extent(self.props.parts(i))),
                    props::MeshId::App(k, v) => ((k, v), scene.models.get(&(k, v)).map_or(0.0, |m| crate::census::extent(&m.parts))),
                };
                for s in spots {
                    out(Seen { source, model, at: Vec3::new(s[0], s[1], s[2]), size: size * s[3] });
                }
            }
            for t in &chunk.trees {
                crate::census::trees(Source::CoverTree, t, out);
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
    pub fn issue(&self, pass: &mut wgpu::RenderPass<'_>, binds: &mut crate::binds::Binds) {
        binds.vertices(pass, 0, &self.mesh.vertices, 0, None);
        binds.vertices(pass, 1, self.instances, 0, None);
        binds.indices(pass, &self.mesh.indices);
        crate::stats::count(self.mesh.count, self.count);
        pass.draw_indexed(0..self.mesh.count, 0, 0..self.count);
    }

    /// The order that keeps a material's draws together and, within it, a mesh's, so its buffers bind once.
    pub fn order(&self) -> (crate::mesh::Material, *const GpuMesh) {
        (self.mesh.material, self.mesh as *const GpuMesh)
    }
}

const BIG_SHADOW_RADIUS: f32 = 80.0;
const TREE_SHADOW_RADIUS: f32 = 150.0;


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

/// `gone`: the distance its props have shrunk away by (`common.wgsl`'s `placed`), so the layer's edge never pops.
fn prop_chunk(device: &wgpu::Device, origin: Vec2, size: f32, placed: Vec<(props::MeshId, glam::Mat4)>, own: bool, gone: f32) -> PropChunk {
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
        let mut model = m.to_cols_array_2d();
        model[0][3] = gone;
        by.entry(id).or_default().push(Instance { model });
    }
    let spots = by.values().map(|list| crate::census::spots(list)).collect();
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
    // Zephyr World's trees as placed (already at their species' heights), each with its own size and lean.
    let trees = own_trees
        .into_iter()
        .map(|((k, v), list)| {
            let list: Vec<glam::Mat4> = list.into_iter().map(|m| crate::dressing::trees::jitter(m, k)).collect();
            let tall = list.iter().map(|m| m.y_axis.length()).fold(0.0, f32::max) * 20.0;
            crate::dressing::trees::group(device, k, v as usize, &list, tall)
        })
        .collect();
    let pad = 8.0;
    PropChunk { groups, trees, spots, min: [origin.x - pad, lo, origin.y - pad], max: [origin.x + size + pad, hi, origin.y + size + pad] }
}
