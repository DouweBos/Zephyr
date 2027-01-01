//! Far trees as two crossed cards carrying pictures of the tree itself, a port of Zephyr World's impostor.gd: each of
//! Zephyr World's tree models photographed once from the front and the side, its colour and its normals, into one
//! atlas with mips, so the cards are lit by the hour like the trees they stand in for. They take over from the near
//! models past 60 m in a dithered band, and stand in the horizon's woods (horizon.rs).

use std::collections::HashMap;

use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

use crate::dressing::trees::{TreeGroup, LOD_DISTANCE};
use crate::dressing::Dressing;
use crate::horizon::Horizon;
use crate::mesh::{Instance, Vertex};

/// Pictures are this many pixels tall, with this many pixels of clear margin round each in the atlas.
const HEIGHT: u32 = 512;
const PAD: u32 = 16;
const MIPS: u32 = 6;
const ATLAS_WIDTH: u32 = 4096;
const COLOUR: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8UnormSrgb;
const NORMAL: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8Unorm;

/// One picture: the tree, the side it's seen from and where it lies in the atlas.
struct Shot {
    tree: (u8, usize),
    toward: Vec3,
    across: Vec3,
    centre: Vec3,
    width: f32,
    tall: f32,
    at: (u32, u32),
    pixels: u32,
}

/// Every tree's cards in one vertex buffer, each drawn by its own stretch of one index buffer (WebGL2 has no base
/// vertex): the card's front picture its first six indices.
pub(crate) struct Cards {
    pub vertices: wgpu::Buffer,
    pub indices: wgpu::Buffer,
    /// Each tree's first index.
    pub first: HashMap<(u8, usize), u32>,
    /// Whether draws may start at an instance (not on WebGL2), so a group's instances are bound once.
    pub first_instance: bool,
}

impl Cards {
    /// Binds `instances` unless they are (`bound`) and draws `count` of them from `first` with the tree's card
    /// indices in `within` (0..12 both pictures, 0..6 the front's).
    pub fn draw(
        &self,
        pass: &mut wgpu::RenderPass<'_>,
        bound: &mut Option<wgpu::Buffer>,
        tree: (u8, usize),
        instances: &wgpu::Buffer,
        (first, count): (u32, u32),
        within: std::ops::Range<u32>,
    ) {
        let Some(&at) = self.first.get(&tree) else { return };
        let stride = size_of::<Instance>() as u64;
        crate::stats::count(within.len() as u32, count);
        let indices = at + within.start..at + within.end;
        if self.first_instance {
            if bound.as_ref() != Some(instances) {
                pass.set_vertex_buffer(1, instances.slice(..));
                *bound = Some(instances.clone());
            }
            pass.draw_indexed(indices, 0, first..first + count);
        } else {
            pass.set_vertex_buffer(1, instances.slice(first as u64 * stride..(first + count) as u64 * stride));
            pass.draw_indexed(indices, 0, 0..count);
        }
    }

    /// Binds the cards' vertices and indices.
    pub fn bind(&self, pass: &mut wgpu::RenderPass<'_>) {
        pass.set_vertex_buffer(0, self.vertices.slice(..));
        pass.set_index_buffer(self.indices.slice(..), wgpu::IndexFormat::Uint32);
    }
}

pub struct Impostors {
    pipeline: wgpu::RenderPipeline,
    horizon_pipeline: wgpu::RenderPipeline,
    group: wgpu::BindGroup,
    pub(crate) cards: Cards,
    pub horizon: Horizon,
    pub shadow: crate::impostor_shadow::ImpostorShadow,
    /// How many broadleaf and conifer models, from the first, the horizon's woods pick among.
    woodland: [usize; 2],
    /// Each loaded tree's kind and model by its species, for the climates' own species (aeolia-climates.md).
    species: HashMap<usize, (u8, usize)>,
}

impl Impostors {
    pub fn new(
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        dressing: &Dressing,
        world: &wgpu::BindGroupLayout,
        shadow: &wgpu::BindGroupLayout,
        common: &str,
        targets: &[Option<wgpu::ColorTargetState>],
    ) -> Impostors {
        let shots = plan(dressing);
        let rows = shots.iter().map(|s| s.at.1).max().unwrap_or(0) + HEIGHT + 2 * PAD;
        let size = (ATLAS_WIDTH, rows.next_multiple_of(1 << (MIPS - 1)));
        let atlas = |format| {
            device.create_texture(&wgpu::TextureDescriptor {
                label: Some("impostor atlas"),
                size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
                mip_level_count: MIPS,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
                texture_binding_view_dimension: None,
            })
        };
        let (colour, normal) = (atlas(COLOUR), atlas(NORMAL));
        bake(device, queue, dressing, &shots, &colour, &normal, size, common);
        halve(device, queue, &colour, &normal, size);

        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("impostor"),
            entries: &[0, 1].map(|binding| wgpu::BindGroupLayoutEntry {
                binding,
                visibility: wgpu::ShaderStages::FRAGMENT,
                ty: wgpu::BindingType::Texture {
                    sample_type: wgpu::TextureSampleType::Float { filterable: true },
                    view_dimension: wgpu::TextureViewDimension::D2,
                    multisampled: false,
                },
                count: None,
            }),
        });
        let colour_view = colour.create_view(&Default::default());
        let group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("impostor"),
            layout: &layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&colour_view) },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(&normal.create_view(&Default::default())) },
            ],
        });
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("impostor"),
            source: wgpu::ShaderSource::Wgsl(format!("{common}\n{}", include_str!("shaders/impostor.wgsl")).into()),
        });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("impostor"),
            bind_group_layouts: &[Some(world), Some(&layout)],
            immediate_size: 0,
        });
        let pipeline = |vs| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some("impostor"),
                layout: Some(&pipeline_layout),
                vertex: wgpu::VertexState {
                    module: &module,
                    entry_point: Some(vs),
                    compilation_options: Default::default(),
                    buffers: &[Some(Vertex::layout()), Some(Instance::layout())],
                },
                primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
                depth_stencil: Some(wgpu::DepthStencilState {
                    format: crate::targets::DEPTH,
                    depth_write_enabled: Some(true),
                    depth_compare: Some(wgpu::CompareFunction::Greater),
                    stencil: Default::default(),
                    bias: Default::default(),
                }),
                multisample: Default::default(),
                fragment: Some(wgpu::FragmentState { module: &module, entry_point: Some("fs_impostor"), compilation_options: Default::default(), targets }),
                multiview_mask: None,
                cache: None,
            })
        };
        let mut cards: std::collections::BTreeMap<(u8, usize), Vec<Vertex>> = Default::default();
        for s in &shots {
            let lo = s.centre - s.across * s.width / 2.0 - Vec3::new(0.0, s.tall / 2.0, 0.0);
            let corners = [lo, lo + s.across * s.width, lo + s.across * s.width + Vec3::Y * s.tall, lo + Vec3::Y * s.tall];
            let local = [(0.0, 1.0), (1.0, 1.0), (1.0, 0.0), (0.0, 0.0)];
            let list = cards.entry(s.tree).or_default();
            for (p, (u, v)) in corners.into_iter().zip(local) {
                list.push(Vertex {
                    position: p.to_array(),
                    normal: s.toward.to_array(),
                    uv: [
                        (s.at.0 + PAD) as f32 / size.0 as f32 + u * s.pixels as f32 / size.0 as f32,
                        (s.at.1 + PAD) as f32 / size.1 as f32 + v * HEIGHT as f32 / size.1 as f32,
                    ],
                    color: [(v * 255.0) as u8, 0, 0, 255],
                });
            }
        }
        let buffer = |contents: &[u8], usage| device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("impostor"), contents, usage });
        Impostors {
            pipeline: pipeline("vs_impostor"),
            horizon_pipeline: pipeline("vs_horizon"),
            group,
            cards: {
                let (mut vertices, mut indices, mut first) = (Vec::new(), Vec::new(), HashMap::new());
                for (key, v) in cards {
                    first.insert(key, indices.len() as u32);
                    let base = vertices.len() as u32;
                    indices.extend([0u32, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7].map(|i| base + i));
                    vertices.extend(v);
                }
                Cards {
                    vertices: buffer(bytemuck::cast_slice(&vertices), wgpu::BufferUsages::VERTEX),
                    indices: buffer(bytemuck::cast_slice(&indices), wgpu::BufferUsages::INDEX),
                    first,
                    first_instance: device.adapter_info().backend != wgpu::Backend::Gl,
                }
            },
            horizon: Horizon::default(),
            shadow: crate::impostor_shadow::ImpostorShadow::new(device, shadow, &colour_view),
            woodland: [0, 2].map(|kind| dressing.trees.get(&kind).map_or(0, |t| crate::dressing::trees::woodland(t))),
            species: dressing.trees.iter().flat_map(|(&k, list)| list.iter().enumerate().map(move |(v, t)| (t.species, (k, v)))).collect(),
        }
    }

    /// Plants the horizon's woods on the level 1 to 3 tiles that came in.
    pub fn update(&mut self, device: &wgpu::Device, ground: &crate::ground::Ground) {
        self.horizon.update(device, ground, self.woodland, &self.species);
    }

    /// The tiles' and the ground cover's trees past their crossover, then the horizon's woods.
    pub fn draw<'a>(
        &self,
        pass: &mut wgpu::RenderPass<'_>,
        groups: impl Iterator<Item = &'a TreeGroup>,
        eye: Vec3,
        sees: &dyn Fn([f32; 3], [f32; 3]) -> bool,
    ) {
        pass.set_pipeline(&self.pipeline);
        pass.set_bind_group(1, &self.group, &[]);
        self.cards.bind(pass);
        let mut bound = None;
        let mut issue = |pass: &mut wgpu::RenderPass<'_>, tree, instances: &wgpu::Buffer, run| {
            self.cards.draw(pass, &mut bound, tree, instances, run, 0..12);
        };
        for g in groups {
            if !sees(g.min.into(), g.max.into()) {
                continue;
            }
            let mut run: Option<(u32, u32)> = None;
            for cell in &g.cells {
                let wanted = eye.distance(cell.centre) + cell.reach > LOD_DISTANCE && sees(cell.min.into(), cell.max.into());
                match &mut run {
                    Some((first, count)) if wanted && *first + *count == cell.first => *count += cell.count,
                    _ => {
                        if let Some((first, count)) = run.take() {
                            issue(pass, (g.kind, g.variant), &g.instances, (first, count));
                        }
                        if wanted {
                            run = Some((cell.first, cell.count));
                        }
                    }
                }
            }
            if let Some((first, count)) = run {
                issue(pass, (g.kind, g.variant), &g.instances, (first, count));
            }
        }
        for level_one in [false, true] {
            pass.set_pipeline(if level_one { &self.horizon_pipeline } else { &self.pipeline });
            for w in self.horizon.tiles.values().flat_map(|(_, w)| w).filter(|w| (w.level == 1) == level_one) {
                if sees(w.min, w.max) {
                    issue(pass, (w.kind, w.variant), &w.instances, (0, w.count));
                }
            }
        }
    }
}

/// Two pictures a tree, from +z and from +x (impostor.gd's views), shelved into the atlas.
fn plan(dressing: &Dressing) -> Vec<Shot> {
    let mut keys: Vec<_> = dressing.trees.keys().copied().collect();
    keys.sort();
    let (mut x, mut y) = (0, 0);
    let mut shots = Vec::new();
    // Today's trees first, then the climates' own, so adding a climate's species moves no picture of today's.
    let order = [false, true].into_iter().flat_map(|late| keys.iter().map(move |&k| (k, late)));
    for (kind, late) in order {
        for (variant, tree) in dressing.trees[&kind].iter().enumerate() {
            if (tree.species >= crate::dressing::trees::TEMPERATE_SPECIES) != late {
                continue;
            }
            let (lo, hi) = tree.bounds;
            // The cards cross at the trunk, not the crown's middle: a lopsided crown's two pictures keep one trunk.
            let centre = Vec3::new(0.0, (lo.y + hi.y) * 0.5, 0.0);
            let width = 2.0 * lo.abs().max(hi.abs()).with_y(0.0).max_element() * 1.04;
            let tall = (hi.y - lo.y) * 1.02;
            let pixels = ((HEIGHT as f32 * width / tall).ceil() as u32).clamp(64, HEIGHT * 2);
            // From +z the picture's left is -x; from +x its left is +z.
            for (toward, across) in [(Vec3::Z, Vec3::X), (Vec3::X, Vec3::NEG_Z)] {
                if x + pixels + 2 * PAD > ATLAS_WIDTH {
                    x = 0;
                    y += HEIGHT + 2 * PAD;
                }
                shots.push(Shot { tree: (kind, variant), toward, across, centre, width, tall, at: (x, y), pixels });
                x += pixels + 2 * PAD;
            }
        }
    }
    shots
}

/// Photographs each tree's full model, unlit, into the atlas's first level.
#[allow(clippy::too_many_arguments)]
fn bake(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    dressing: &Dressing,
    shots: &[Shot],
    colour: &wgpu::Texture,
    normal: &wgpu::Texture,
    size: (u32, u32),
    common: &str,
) {
    let source = format!(
        "{common}\n{}\n{}\n{}",
        include_str!("shaders/dressing_common.wgsl"),
        include_str!("shaders/dressing.wgsl"),
        include_str!("shaders/impostor_bake.wgsl")
    );
    let module = device.create_shader_module(wgpu::ShaderModuleDescriptor { label: Some("impostor bake"), source: wgpu::ShaderSource::Wgsl(source.into()) });
    let globals_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
        label: Some("impostor bake"),
        entries: &[wgpu::BindGroupLayoutEntry {
            binding: 0,
            visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
            ty: wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, has_dynamic_offset: false, min_binding_size: None },
            count: None,
        }],
    });
    let layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
        label: Some("impostor bake"),
        bind_group_layouts: &[Some(&globals_layout), Some(&dressing.layouts.material)],
        immediate_size: 0,
    });
    let targets = [COLOUR, NORMAL].map(|format| Some(wgpu::ColorTargetState { format, blend: None, write_mask: wgpu::ColorWrites::ALL }));
    let pipeline = |fs| {
        device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("impostor bake"),
            layout: Some(&layout),
            vertex: wgpu::VertexState {
                module: &module,
                entry_point: Some("vs_tree"),
                compilation_options: Default::default(),
                buffers: &[Some(Vertex::layout()), Some(Instance::layout())],
            },
            primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: Some(true),
                depth_compare: Some(wgpu::CompareFunction::Less),
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            fragment: Some(wgpu::FragmentState { module: &module, entry_point: Some(fs), compilation_options: Default::default(), targets: &targets }),
            multiview_mask: None,
            cache: None,
        })
    };
    let (leaves, bark) = (pipeline("fs_bake_leaves"), pipeline("fs_bake_bark"));
    let identity = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("impostor bake"),
        contents: bytemuck::bytes_of(&Instance::IDENTITY),
        usage: wgpu::BufferUsages::VERTEX,
    });
    // Each shot's globals (common.wgsl's layout): an orthographic view, the camera slot at the tree's origin so it
    // never crosses over, no wind, and the sun slot holding the side it's seen from.
    let groups: Vec<wgpu::BindGroup> = shots
        .iter()
        .map(|s| {
            let eye = s.centre + s.toward * 80.0;
            let view = Mat4::from_cols(s.across.extend(0.0), Vec3::Y.extend(0.0), s.toward.extend(0.0), eye.extend(1.0)).inverse();
            let half = s.tall * s.pixels as f32 / HEIGHT as f32 / 2.0;
            // Orthographic, depth 0 to 1 from 1 m to 200 m in front.
            let projection = Mat4::from_cols(
                glam::Vec4::new(1.0 / half, 0.0, 0.0, 0.0),
                glam::Vec4::new(0.0, 2.0 / s.tall, 0.0, 0.0),
                glam::Vec4::new(0.0, 0.0, -1.0 / 199.0, 0.0),
                glam::Vec4::new(0.0, 0.0, -1.0 / 199.0, 1.0),
            );
            let mut globals = vec![0.0f32; size_of::<crate::Globals>() / 4];
            let m = (projection * view).to_cols_array();
            for k in 0..3 {
                globals[k * 16..k * 16 + 16].copy_from_slice(&m);
            }
            let sun = std::mem::offset_of!(crate::Globals, sun) / 4;
            globals[sun..sun + 3].copy_from_slice(&s.toward.to_array());
            let buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("impostor bake"),
                contents: bytemuck::cast_slice(&globals),
                usage: wgpu::BufferUsages::UNIFORM,
            });
            device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("impostor bake"),
                layout: &globals_layout,
                entries: &[wgpu::BindGroupEntry { binding: 0, resource: buffer.as_entire_binding() }],
            })
        })
        .collect();
    let depth = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("impostor bake depth"),
        size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Depth32Float,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let level = |t: &wgpu::Texture| t.create_view(&wgpu::TextureViewDescriptor { base_mip_level: 0, mip_level_count: Some(1), ..Default::default() });
    let (colour_view, normal_view, depth_view) = (level(colour), level(normal), depth.create_view(&Default::default()));
    let mut encoder = device.create_command_encoder(&Default::default());
    {
        let attachment = |view| {
            Some(wgpu::RenderPassColorAttachment {
                view,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT), store: wgpu::StoreOp::Store },
            })
        };
        let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: Some("impostor bake"),
            color_attachments: &[attachment(&colour_view), attachment(&normal_view)],
            depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                view: &depth_view,
                depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Discard }),
                stencil_ops: None,
            }),
            timestamp_writes: None,
            occlusion_query_set: None,
            multiview_mask: None,
        });
        pass.set_vertex_buffer(1, identity.slice(..));
        for (s, group) in shots.iter().zip(&groups) {
            let (x, y) = (s.at.0 + PAD, s.at.1 + PAD);
            pass.set_viewport(x as f32, y as f32, s.pixels as f32, HEIGHT as f32, 0.0, 1.0);
            pass.set_scissor_rect(x, y, s.pixels, HEIGHT);
            pass.set_bind_group(0, group, &[]);
            let tree = &dressing.trees[&s.tree.0][s.tree.1];
            for part in &tree.near {
                pass.set_pipeline(if part.bark { &bark } else { &leaves });
                pass.set_bind_group(1, &part.material.bind_group, &[]);
                pass.set_vertex_buffer(0, part.mesh.vertices.slice(..));
                pass.set_index_buffer(part.mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..part.mesh.count, 0, 0..1);
            }
        }
    }
    queue.submit([encoder.finish()]);
}

/// The atlas's mips, each level a box filter of the one above (premultiplied, so no dark fringes creep in).
fn halve(device: &wgpu::Device, queue: &wgpu::Queue, colour: &wgpu::Texture, normal: &wgpu::Texture, size: (u32, u32)) {
    let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
        label: Some("impostor mips"),
        source: wgpu::ShaderSource::Wgsl(include_str!("shaders/impostor_mips.wgsl").into()),
    });
    let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
        label: Some("impostor mips"),
        entries: &[0, 1].map(|binding| wgpu::BindGroupLayoutEntry {
            binding,
            visibility: wgpu::ShaderStages::FRAGMENT,
            ty: wgpu::BindingType::Texture {
                sample_type: wgpu::TextureSampleType::Float { filterable: false },
                view_dimension: wgpu::TextureViewDimension::D2,
                multisampled: false,
            },
            count: None,
        }),
    });
    let pipeline_layout =
        device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor { label: Some("impostor mips"), bind_group_layouts: &[Some(&layout)], immediate_size: 0 });
    let targets = [COLOUR, NORMAL].map(|format| Some(wgpu::ColorTargetState { format, blend: None, write_mask: wgpu::ColorWrites::ALL }));
    let pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
        label: Some("impostor mips"),
        layout: Some(&pipeline_layout),
        vertex: wgpu::VertexState { module: &module, entry_point: Some("vs_full"), compilation_options: Default::default(), buffers: &[] },
        primitive: Default::default(),
        depth_stencil: None,
        multisample: Default::default(),
        fragment: Some(wgpu::FragmentState { module: &module, entry_point: Some("fs_halve"), compilation_options: Default::default(), targets: &targets }),
        multiview_mask: None,
        cache: None,
    });
    let level = |t: &wgpu::Texture, l| t.create_view(&wgpu::TextureViewDescriptor { base_mip_level: l, mip_level_count: Some(1), ..Default::default() });
    let mut encoder = device.create_command_encoder(&Default::default());
    for l in 1..MIPS {
        let group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("impostor mips"),
            layout: &layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&level(colour, l - 1)) },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(&level(normal, l - 1)) },
            ],
        });
        let (c, n) = (level(colour, l), level(normal, l));
        let attachment = |view| {
            Some(wgpu::RenderPassColorAttachment {
                view,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT), store: wgpu::StoreOp::Store },
            })
        };
        let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: Some("impostor mips"),
            color_attachments: &[attachment(&c), attachment(&n)],
            depth_stencil_attachment: None,
            timestamp_writes: None,
            occlusion_query_set: None,
            multiview_mask: None,
        });
        pass.set_pipeline(&pipeline);
        pass.set_bind_group(0, &group, &[]);
        pass.set_viewport(0.0, 0.0, (size.0 >> l) as f32, (size.1 >> l) as f32, 0.0, 1.0);
        pass.draw(0..3, 0..1);
    }
    queue.submit([encoder.finish()]);
}
