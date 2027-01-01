//! Far trees' shadows from their impostors: past the crossover each tree casts its front picture on one card facing
//! the sun, rather than running its mid model's vertices and leaf cut-outs into the far cascade.

use glam::Vec3;

use crate::dressing::trees::TreeGroup;
use crate::impostor::Impostors;
use crate::mesh::{Instance, Vertex};

pub struct ImpostorShadow {
    pipeline: wgpu::RenderPipeline,
    group: wgpu::BindGroup,
}

impl ImpostorShadow {
    pub fn new(device: &wgpu::Device, shadow: &wgpu::BindGroupLayout, picture: &wgpu::TextureView) -> Self {
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("impostor shadow"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
            ],
        });
        let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("impostor shadow"),
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            mipmap_filter: wgpu::MipmapFilterMode::Linear,
            ..Default::default()
        });
        let group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("impostor shadow"),
            layout: &layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(picture) },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&sampler) },
            ],
        });
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("impostor shadow"),
            source: wgpu::ShaderSource::Wgsl(include_str!("shaders/impostor_shadow.wgsl").into()),
        });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("impostor shadow"),
            bind_group_layouts: &[Some(shadow), Some(&layout)],
            immediate_size: 0,
        });
        let pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("impostor shadow"),
            layout: Some(&pipeline_layout),
            vertex: wgpu::VertexState {
                module: &module,
                entry_point: Some("vs_impostor_shadow"),
                compilation_options: Default::default(),
                buffers: &[Some(Vertex::layout()), Some(Instance::layout())],
            },
            primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: crate::targets::DEPTH,
                depth_write_enabled: Some(true),
                depth_compare: Some(wgpu::CompareFunction::LessEqual),
                stencil: Default::default(),
                bias: wgpu::DepthBiasState { constant: 2, slope_scale: 2.0, clamp: 0.0 },
            }),
            multisample: Default::default(),
            fragment: Some(wgpu::FragmentState {
                module: &module,
                entry_point: Some("fs_impostor_shadow"),
                compilation_options: Default::default(),
                targets: &[],
            }),
            multiview_mask: None,
            cache: None,
        });
        Self { pipeline, group }
    }

    /// Casts the cells of `groups` whose trees all stand past `from` into a cascade whose group 0 is `light`.
    pub fn draw<'a>(
        &self,
        pass: &mut wgpu::RenderPass<'_>,
        impostors: &Impostors,
        groups: impl Iterator<Item = &'a TreeGroup>,
        light: &wgpu::BindGroup,
        eye: Vec3,
        from: f32,
        sees: &dyn Fn([f32; 3], [f32; 3]) -> bool,
    ) {
        pass.set_pipeline(&self.pipeline);
        pass.set_bind_group(0, light, &[]);
        pass.set_bind_group(1, &self.group, &[]);
        pass.set_index_buffer(impostors.indices.slice(..), wgpu::IndexFormat::Uint32);
        let stride = size_of::<Instance>() as u64;
        for g in groups {
            let Some(card) = impostors.cards.get(&(g.kind, g.variant)) else { continue };
            if !sees(g.min.into(), g.max.into()) {
                continue;
            }
            pass.set_vertex_buffer(0, card.vertices.slice(..));
            let mut run: Option<(u32, u32)> = None;
            let flush = |run: &mut Option<(u32, u32)>, pass: &mut wgpu::RenderPass<'_>| {
                if let Some((first, count)) = run.take() {
                    pass.set_vertex_buffer(1, g.instances.slice(first as u64 * stride..(first + count) as u64 * stride));
                    // The front picture's card alone.
                    crate::stats::count(6, count);
                    pass.draw_indexed(0..6, 0, 0..count);
                }
            };
            for cell in &g.cells {
                let wanted = eye.distance(cell.centre) - cell.reach >= from && sees(cell.min.into(), cell.max.into());
                match &mut run {
                    Some((first, count)) if wanted && *first + *count == cell.first => *count += cell.count,
                    _ => {
                        flush(&mut run, pass);
                        if wanted {
                            run = Some((cell.first, cell.count));
                        }
                    }
                }
            }
            flush(&mut run, pass);
        }
    }
}
