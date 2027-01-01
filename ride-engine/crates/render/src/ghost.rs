//! Your best's ghost through a segment (`shaders/ghost.wgsl`): drawn after post onto the finished frame through the
//! unjittered camera, so the temporal resolve never sees it and it can't shimmer or smear. A depth pass of its own keeps
//! only its nearest surface (no doubled layers where a leg crosses the bike), then the colour pass blends that over the
//! frame, hidden where the scene's depth says something stands in front. It's in no shadow cascade and no rider list.

use glam::Vec3;
use wgpu::util::DeviceExt;

use crate::dressing::material::Layouts;
use crate::dressing::rider::SkinnedVertex;
use crate::mesh::{Instance, Vertex};
use crate::scene::Rider;
use crate::targets::{target, Target, DEPTH};

/// The pale cool sheen it's washed toward, and how opaque it is where it faces the camera.
const TINT: [f32; 4] = [0.82, 0.9, 1.0, 0.45];

#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct GhostUniform {
    sizes: [f32; 4],
    tint: [f32; 4],
}

pub struct Ghost {
    depth_skinned: wgpu::RenderPipeline,
    depth_flat: wgpu::RenderPipeline,
    colour_skinned: wgpu::RenderPipeline,
    colour_flat: wgpu::RenderPipeline,
    layout: wgpu::BindGroupLayout,
    uniform: wgpu::Buffer,
    depth: Option<((u32, u32), Target)>,
}

/// What a frame draws the ghost into and over.
pub struct Into<'a> {
    pub world: &'a wgpu::BindGroup,
    pub view: &'a wgpu::TextureView,
    pub scene_depth: &'a wgpu::TextureView,
    pub render: (u32, u32),
    pub output: (u32, u32),
    pub eye: Vec3,
}

impl Ghost {
    pub fn new(device: &wgpu::Device, world: &wgpu::BindGroupLayout, layouts: &Layouts, format: wgpu::TextureFormat) -> Ghost {
        let source = format!(
            "{}\n{}\n{}",
            include_str!("shaders/common.wgsl"),
            include_str!("shaders/dressing_common.wgsl"),
            include_str!("shaders/ghost.wgsl")
        );
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor { label: Some("ghost"), source: wgpu::ShaderSource::Wgsl(source.into()) });
        let entry = |binding, ty| wgpu::BindGroupLayoutEntry { binding, visibility: wgpu::ShaderStages::VERTEX_FRAGMENT, ty, count: None };
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("ghost"),
            entries: &[
                entry(0, wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, has_dynamic_offset: false, min_binding_size: None }),
                entry(1, wgpu::BindingType::Texture { sample_type: wgpu::TextureSampleType::Depth, view_dimension: wgpu::TextureViewDimension::D2, multisampled: false }),
            ],
        });
        let skinned_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("ghost skinned"),
            bind_group_layouts: &[Some(world), Some(&layouts.material), Some(&layouts.joints), Some(&layout)],
            immediate_size: 0,
        });
        let flat_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("ghost flat"),
            bind_group_layouts: &[Some(world), None, None, Some(&layout)],
            immediate_size: 0,
        });
        let skinned = [Some(SkinnedVertex::layout())];
        let flat = [Some(Vertex::layout()), Some(Instance::layout())];
        let premultiplied = wgpu::BlendState {
            color: wgpu::BlendComponent { src_factor: wgpu::BlendFactor::One, dst_factor: wgpu::BlendFactor::OneMinusSrcAlpha, operation: wgpu::BlendOperation::Add },
            alpha: wgpu::BlendComponent::OVER,
        };
        let colour = [Some(wgpu::ColorTargetState { format, blend: Some(premultiplied), write_mask: wgpu::ColorWrites::COLOR })];
        let pipeline = |label, layout: &wgpu::PipelineLayout, vs, fs: Option<&str>, buffers: &[Option<wgpu::VertexBufferLayout>], depth_only: bool| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(layout),
                vertex: wgpu::VertexState { module: &module, entry_point: Some(vs), compilation_options: Default::default(), buffers },
                primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
                depth_stencil: Some(wgpu::DepthStencilState {
                    format: DEPTH,
                    depth_write_enabled: Some(depth_only),
                    depth_compare: Some(if depth_only { wgpu::CompareFunction::Greater } else { wgpu::CompareFunction::Equal }),
                    stencil: Default::default(),
                    bias: Default::default(),
                }),
                multisample: Default::default(),
                fragment: fs.map(|fs| wgpu::FragmentState {
                    module: &module,
                    entry_point: Some(fs),
                    compilation_options: Default::default(),
                    targets: if depth_only { &[] } else { &colour },
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        let uniform = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("ghost"),
            contents: bytemuck::bytes_of(&GhostUniform { sizes: [1.0; 4], tint: TINT }),
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
        });
        Ghost {
            depth_skinned: pipeline("ghost depth skinned", &skinned_layout, "vs_ghost_skinned", Some("fs_ghost_cut"), &skinned, true),
            depth_flat: pipeline("ghost depth flat", &flat_layout, "vs_ghost_flat", None, &flat, true),
            colour_skinned: pipeline("ghost skinned", &skinned_layout, "vs_ghost_skinned", Some("fs_ghost_skinned"), &skinned, false),
            colour_flat: pipeline("ghost flat", &flat_layout, "vs_ghost_flat", Some("fs_ghost_flat"), &flat, false),
            layout,
            uniform,
            depth: None,
        }
    }

    /// Draws `rider` as the ghost over `into.view`.
    pub fn draw(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, encoder: &mut wgpu::CommandEncoder, rider: &Rider, into: Into) {
        if self.depth.as_ref().map(|(size, _)| *size) != Some(into.output) {
            self.depth = Some((into.output, target(device, "ghost depth", into.output, DEPTH)));
        }
        let Some((_, depth)) = &self.depth else { return };
        let (r, o) = (into.render, into.output);
        let uniform = GhostUniform { sizes: [r.0 as f32, r.1 as f32, o.0 as f32, o.1 as f32], tint: TINT };
        queue.write_buffer(&self.uniform, 0, bytemuck::bytes_of(&uniform));
        let group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("ghost"),
            layout: &self.layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: self.uniform.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(into.scene_depth) },
            ],
        });
        for depth_only in [true, false] {
            let colour: Vec<Option<wgpu::RenderPassColorAttachment>> = (!depth_only).then(|| wgpu::RenderPassColorAttachment {
                view: into.view,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load: wgpu::LoadOp::Load, store: wgpu::StoreOp::Store },
            }).into_iter().map(Some).collect();
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some(if depth_only { "ghost depth" } else { "ghost" }),
                color_attachments: &colour,
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &depth.view,
                    depth_ops: Some(wgpu::Operations {
                        load: if depth_only { wgpu::LoadOp::Clear(0.0) } else { wgpu::LoadOp::Load },
                        store: wgpu::StoreOp::Store,
                    }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_bind_group(0, into.world, &[]);
            pass.set_bind_group(3, &group, &[]);
            if let Some(body) = &rider.dressed {
                pass.set_pipeline(if depth_only { &self.depth_skinned } else { &self.colour_skinned });
                pass.set_bind_group(2, &body.joints_group, &[]);
                let distance = (body.centre - into.eye).length();
                for part in &body.parts {
                    let (indices, count) = part.level(distance, 0.0);
                    pass.set_bind_group(1, &part.material.bind_group, &[]);
                    pass.set_vertex_buffer(0, part.vertices.slice(..));
                    pass.set_index_buffer(indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..count, 0, 0..1);
                }
            }
            pass.set_pipeline(if depth_only { &self.depth_flat } else { &self.colour_flat });
            for piece in &rider.pieces {
                let distance = (piece.place.w_axis.truncate() - into.eye).length();
                for mesh in &piece.parts {
                    let (indices, count) = mesh.level(distance, 0.0);
                    pass.set_vertex_buffer(0, mesh.vertices.slice(..));
                    pass.set_vertex_buffer(1, piece.instance.slice(..));
                    pass.set_index_buffer(indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..count, 0, 0..1);
                }
            }
        }
    }
}
