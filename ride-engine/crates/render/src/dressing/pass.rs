//! The renderer's side of the dressing: the trees' and bodies' pipelines, and their draws into the scene and the sun's
//! shadow cascades. Each tree cell picks its levels by distance; neighbouring cells drawing the same level share a draw.

use glam::Vec3;

use super::material::Layouts;
use super::rider::SkinnedVertex;
use super::trees::{Part, TreeGroup, LOD_DISTANCE, LOD_MARGIN, LOD_NEAR};
use crate::binds::Binds;
use crate::mesh::{Instance, Vertex};
use crate::scene::Scene;
use crate::targets::{DEPTH, HDR, MOTION};

pub struct Pass {
    leaves: wgpu::RenderPipeline,
    bark: wgpu::RenderPipeline,
    body: wgpu::RenderPipeline,
    tree_shadow: wgpu::RenderPipeline,
    body_shadow: wgpu::RenderPipeline,
    first_instance: bool,
}

type Sees<'a> = &'a dyn Fn([f32; 3], [f32; 3]) -> bool;

/// One instanced draw of a tree part over a run of instances.
struct TreeDraw<'a> {
    part: &'a Part,
    instances: &'a wgpu::Buffer,
    first: u32,
    count: u32,
}

impl Pass {
    pub fn new(device: &wgpu::Device, world: &wgpu::BindGroupLayout, shadow: &wgpu::BindGroupLayout, layouts: &Layouts, common: &str) -> Pass {
        let shared = include_str!("../shaders/dressing_common.wgsl");
        let module = |label, source: String| {
            device.create_shader_module(wgpu::ShaderModuleDescriptor { label: Some(label), source: wgpu::ShaderSource::Wgsl(source.into()) })
        };
        let surfaces = module("dressing", format!("{common}\n{shared}\n{}", include_str!("../shaders/dressing.wgsl")));
        let shadows = module("dressing shadow", format!("{shared}\n{}", include_str!("../shaders/dressing_shadow.wgsl")));
        let layout = |groups: &[&wgpu::BindGroupLayout]| {
            let groups: Vec<Option<&wgpu::BindGroupLayout>> = groups.iter().map(|g| Some(*g)).collect();
            device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor { label: Some("dressing"), bind_group_layouts: &groups, immediate_size: 0 })
        };
        let trees = layout(&[world, &layouts.material]);
        let bodies = layout(&[world, &layouts.material, &layouts.joints]);
        let tree_shadows = layout(&[shadow, &layouts.material]);
        let body_shadows = layout(&[shadow, &layouts.material, &layouts.joints]);
        let flat = [Some(Vertex::layout()), Some(Instance::layout())];
        let skinned = [Some(SkinnedVertex::layout())];
        let colour = [
            Some(wgpu::ColorTargetState { format: HDR, blend: None, write_mask: wgpu::ColorWrites::ALL }),
            Some(wgpu::ColorTargetState { format: MOTION, blend: None, write_mask: wgpu::ColorWrites::ALL }),
        ];
        let pipeline = |layout: &wgpu::PipelineLayout, module: &wgpu::ShaderModule, vs, fs, buffers: &[Option<wgpu::VertexBufferLayout>], shadow: bool| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(fs),
                layout: Some(layout),
                vertex: wgpu::VertexState { module, entry_point: Some(vs), compilation_options: Default::default(), buffers },
                primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
                depth_stencil: Some(wgpu::DepthStencilState {
                    format: DEPTH,
                    depth_write_enabled: Some(true),
                    depth_compare: Some(if shadow { wgpu::CompareFunction::LessEqual } else { wgpu::CompareFunction::Greater }),
                    stencil: Default::default(),
                    bias: if shadow { wgpu::DepthBiasState { constant: 2, slope_scale: 2.0, clamp: 0.0 } } else { Default::default() },
                }),
                multisample: Default::default(),
                fragment: Some(wgpu::FragmentState {
                    module,
                    entry_point: Some(fs),
                    compilation_options: Default::default(),
                    targets: if shadow { &[] } else { &colour },
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        Pass {
            leaves: pipeline(&trees, &surfaces, "vs_tree", "fs_leaves", &flat, false),
            bark: pipeline(&trees, &surfaces, "vs_tree", "fs_bark", &flat, false),
            body: pipeline(&bodies, &surfaces, "vs_skinned", "fs_body", &skinned, false),
            tree_shadow: pipeline(&tree_shadows, &shadows, "vs_tree_shadow", "fs_tree_shadow", &flat, true),
            body_shadow: pipeline(&body_shadows, &shadows, "vs_body_shadow", "fs_body_shadow", &skinned, true),
            first_instance: Binds::new(device).first_instance,
        }
    }

    /// The trees' draws for an eye at `eye`, or the sun's when `shadow` is where the impostors' shadows take over: it
    /// casts from the mid models alone out to there; `extra` are groups placed by the renderer itself (the ground
    /// cover's woods).
    fn tree_draws<'a>(scene: &'a Scene, extra: &[&'a TreeGroup], sees: Sees, eye: Vec3, shadow: Option<f32>) -> Vec<TreeDraw<'a>> {
        let Some(dressing) = &scene.dressing else { return Vec::new() };
        let mut out = Vec::new();
        for tile in scene.tiles.values().map(|t| t.trees.iter().collect::<Vec<_>>()).chain([extra.to_vec()]) {
            for g in tile {
                if !sees(g.min.into(), g.max.into()) {
                    continue;
                }
                let Some(tree) = dressing.trees.get(&g.kind).and_then(|t| t.get(g.variant)) else { continue };
                let mid = if tree.mid.is_empty() { &tree.near } else { &tree.mid };
                // Runs of consecutive cells drawing the near and mid levels.
                let (mut near_run, mut mid_run): (Option<(u32, u32)>, Option<(u32, u32)>) = (None, None);
                let flush = |run: &mut Option<(u32, u32)>, parts: &'a [Part], out: &mut Vec<TreeDraw<'a>>| {
                    if let Some((first, count)) = run.take() {
                        out.extend(parts.iter().map(|part| TreeDraw { part, instances: &g.instances, first, count }));
                    }
                };
                for cell in &g.cells {
                    let visible = sees(cell.min.into(), cell.max.into());
                    let d = eye.distance(cell.centre);
                    let (near, far) = match () {
                        _ if !visible => (false, false),
                        _ if shadow.is_some() => (false, shadow.is_some_and(|from| d - cell.reach < from)),
                        _ if tree.mid.is_empty() => (d - cell.reach < LOD_DISTANCE + LOD_MARGIN, false),
                        _ => (d - cell.reach < LOD_NEAR + LOD_MARGIN, d + cell.reach > LOD_NEAR && d - cell.reach < LOD_DISTANCE + LOD_MARGIN),
                    };
                    for (wanted, run, parts) in [(near, &mut near_run, &tree.near), (far, &mut mid_run, mid)] {
                        match run {
                            Some((first, count)) if wanted && *first + *count == cell.first => *count += cell.count,
                            _ => {
                                flush(run, parts, &mut out);
                                if wanted {
                                    *run = Some((cell.first, cell.count));
                                }
                            }
                        }
                    }
                }
                flush(&mut near_run, &tree.near, &mut out);
                flush(&mut mid_run, mid, &mut out);
            }
        }
        out
    }

    /// Issues `draws`, a part's together, so its material and mesh are bound once for every group drawing it.
    fn issue(pass: &mut wgpu::RenderPass<'_>, binds: &mut Binds, draws: &mut [&TreeDraw]) {
        draws.sort_by_key(|d| d.part as *const Part);
        for d in draws {
            binds.group(pass, 1, &d.part.material.bind_group);
            binds.vertices(pass, 0, &d.part.mesh.vertices, 0, None);
            binds.indices(pass, &d.part.mesh.indices);
            crate::stats::count(d.part.mesh.count, d.count);
            binds.instanced(pass, d.instances, size_of::<Instance>() as u64, (d.first, d.count), 0..d.part.mesh.count);
        }
    }

    /// Draws the dressing into the scene pass, whose group 0 (the world) is already bound.
    pub fn draw(&self, pass: &mut wgpu::RenderPass<'_>, scene: &Scene, extra: &[&TreeGroup], sees: Sees) {
        self.draw_at(pass, scene, extra, sees, scene.camera.transform.w_axis.truncate());
    }

    /// `draw` with its levels of detail picked from `eye`: a gate's window draws from a camera carried through it.
    pub fn draw_at(&self, pass: &mut wgpu::RenderPass<'_>, scene: &Scene, extra: &[&TreeGroup], sees: Sees, eye: Vec3) {
        let draws = Self::tree_draws(scene, extra, sees, eye, None);
        let mut binds = Binds::with(self.first_instance);
        for (pipeline, bark) in [(&self.leaves, false), (&self.bark, true)] {
            pass.set_pipeline(pipeline);
            Self::issue(pass, &mut binds, &mut draws.iter().filter(|d| d.part.bark == bark).collect::<Vec<_>>());
        }
        self.bodies(pass, scene, &self.body, None, sees, eye);
    }

    /// The bodies alone, at their levels of detail from `eye`, into a pass whose group 0 is already bound.
    pub fn bodies_at(&self, pass: &mut wgpu::RenderPass<'_>, scene: &Scene, sees: Sees, eye: Vec3) {
        self.bodies(pass, scene, &self.body, None, sees, eye);
    }

    /// Draws the dressing's shadow casters into one cascade, whose group 0 is `light`: the trees' mid models nearer
    /// than `impostors_from`, where their impostors' shadows take over, and the bodies as coarse as its `texel` allows.
    #[allow(clippy::too_many_arguments)]
    pub fn shadow(
        &self,
        pass: &mut wgpu::RenderPass<'_>,
        scene: &Scene,
        extra: &[&TreeGroup],
        light: &wgpu::BindGroup,
        impostors_from: f32,
        texel: f32,
        sees: Sees,
    ) {
        pass.set_pipeline(&self.tree_shadow);
        pass.set_bind_group(0, light, &[]);
        let eye = scene.camera.transform.w_axis.truncate();
        let draws = Self::tree_draws(scene, extra, sees, eye, Some(impostors_from));
        Self::issue(pass, &mut Binds::with(self.first_instance), &mut draws.iter().collect::<Vec<_>>());
        self.bodies(pass, scene, &self.body_shadow, Some(texel), sees, eye);
    }

    /// Every body, or (`shadow` a cascade's texel) its merged opaque caster and its cut-out parts.
    fn bodies(&self, pass: &mut wgpu::RenderPass<'_>, scene: &Scene, pipeline: &wgpu::RenderPipeline, shadow: Option<f32>, sees: Sees, eye: Vec3) {
        pass.set_pipeline(pipeline);
        for rider in scene.riders.iter().flatten() {
            let Some(body) = &rider.dressed else { continue };
            let c = body.centre;
            if !sees((c - Vec3::splat(1.6)).into(), (c + Vec3::splat(1.6)).into()) {
                continue;
            }
            pass.set_bind_group(2, &body.joints_group, &[]);
            let distance = (c - eye).length();
            let merged = shadow.and(body.shadow.as_ref());
            if let Some((caster, material)) = merged {
                pass.set_bind_group(1, &body.parts[*material].material.bind_group, &[]);
                pass.set_vertex_buffer(0, caster.vertices.slice(..));
                pass.set_index_buffer(caster.indices.slice(..), wgpu::IndexFormat::Uint32);
                crate::stats::count(caster.count, 1);
                pass.draw_indexed(0..caster.count, 0, 0..1);
            }
            let mut bound = false;
            for part in body.parts.iter().filter(|p| merged.is_none() || p.cutout) {
                if !bound {
                    pass.set_vertex_buffer(0, body.vertices.slice(..));
                    pass.set_index_buffer(body.indices.slice(..), wgpu::IndexFormat::Uint32);
                    bound = true;
                }
                let indices = part.level(distance, shadow.unwrap_or(0.0));
                pass.set_bind_group(1, &part.material.bind_group, &[]);
                crate::stats::count(indices.len() as u32, 1);
                pass.draw_indexed(indices, 0, 0..1);
            }
        }
    }
}
