//! After the scene: the temporal resolve (TAAU) into the history, bloom down and up its chain, then the output pass
//! that tonemaps and grades onto the screen.

use bytemuck::{Pod, Zeroable};

use crate::targets::{HDR, Targets};

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable, Default)]
pub struct PostUniform {
    pub sizes: [f32; 4],
    pub params: [f32; 4],
    pub jitter: [f32; 4],
    /// x rain, y daylight, z time in seconds, w the wind across the view
    pub weather: [f32; 4],
    /// The climates' grade round the camera: x warmth, y saturation, z contrast (0, 1, 1 changes nothing)
    pub grade: [f32; 4],
}

pub struct Post {
    layout: wgpu::BindGroupLayout,
    resolve: wgpu::RenderPipeline,
    down: wgpu::RenderPipeline,
    up: wgpu::RenderPipeline,
    output: wgpu::RenderPipeline,
    /// The first downsample thresholds; the rest of the chain doesn't.
    uniform: wgpu::Buffer,
    plain: wgpu::Buffer,
    sampler: wgpu::Sampler,
    black: wgpu::TextureView,
}

fn texture_entry(binding: u32) -> wgpu::BindGroupLayoutEntry {
    wgpu::BindGroupLayoutEntry {
        binding,
        visibility: wgpu::ShaderStages::FRAGMENT,
        ty: wgpu::BindingType::Texture {
            sample_type: wgpu::TextureSampleType::Float { filterable: true },
            view_dimension: wgpu::TextureViewDimension::D2,
            multisampled: false,
        },
        count: None,
    }
}

impl Post {
    pub fn new(device: &wgpu::Device, queue: &wgpu::Queue, format: wgpu::TextureFormat) -> Self {
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("post"),
            source: wgpu::ShaderSource::Wgsl(include_str!("shaders/post.wgsl").into()),
        });
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("post"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                texture_entry(1),
                texture_entry(2),
                texture_entry(3),
                wgpu::BindGroupLayoutEntry {
                    binding: 4,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
                texture_entry(5),
                texture_entry(6),
            ],
        });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("post"),
            bind_group_layouts: &[Some(&layout)],
            immediate_size: 0,
        });
        let pipeline = |label, fs, format, blend| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(&pipeline_layout),
                vertex: wgpu::VertexState {
                    module: &module,
                    entry_point: Some("vs_screen"),
                    compilation_options: Default::default(),
                    buffers: &[],
                },
                primitive: Default::default(),
                depth_stencil: None,
                multisample: Default::default(),
                fragment: Some(wgpu::FragmentState {
                    module: &module,
                    entry_point: Some(fs),
                    compilation_options: Default::default(),
                    targets: &[Some(wgpu::ColorTargetState { format, blend, write_mask: wgpu::ColorWrites::ALL })],
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        let add = wgpu::BlendState {
            color: wgpu::BlendComponent {
                src_factor: wgpu::BlendFactor::One,
                dst_factor: wgpu::BlendFactor::One,
                operation: wgpu::BlendOperation::Add,
            },
            alpha: wgpu::BlendComponent::REPLACE,
        };
        let buffer = |label| {
            device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(label),
                size: size_of::<PostUniform>() as u64,
                usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            })
        };
        let black = device.create_texture(&wgpu::TextureDescriptor {
            label: Some("black"),
            size: wgpu::Extent3d { width: 1, height: 1, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: wgpu::TextureFormat::Rgba8Unorm,
            usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
            view_formats: &[],
            texture_binding_view_dimension: None,
        });
        queue.write_texture(
            black.as_image_copy(),
            &[0, 0, 0, 255],
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(4), rows_per_image: None },
            wgpu::Extent3d { width: 1, height: 1, depth_or_array_layers: 1 },
        );
        Self {
            resolve: pipeline("resolve", "fs_resolve", HDR, None),
            down: pipeline("bloom down", "fs_bloom_down", HDR, None),
            up: pipeline("bloom up", "fs_bloom_up", HDR, Some(add)),
            output: pipeline("output", "fs_output", format, None),
            layout,
            uniform: buffer("post"),
            plain: buffer("post plain"),
            sampler: device.create_sampler(&wgpu::SamplerDescriptor {
                mag_filter: wgpu::FilterMode::Linear,
                min_filter: wgpu::FilterMode::Linear,
                ..Default::default()
            }),
            black: black.create_view(&Default::default()),
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn group(
        &self,
        device: &wgpu::Device,
        uniform: &wgpu::Buffer,
        scene: &wgpu::TextureView,
        motion: &wgpu::TextureView,
        history: &wgpu::TextureView,
        bloom: &wgpu::TextureView,
        reflection: &wgpu::TextureView,
    ) -> wgpu::BindGroup {
        device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: None,
            layout: &self.layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: uniform.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(scene) },
                wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(motion) },
                wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(history) },
                wgpu::BindGroupEntry { binding: 4, resource: wgpu::BindingResource::Sampler(&self.sampler) },
                wgpu::BindGroupEntry { binding: 5, resource: wgpu::BindingResource::TextureView(bloom) },
                wgpu::BindGroupEntry { binding: 6, resource: wgpu::BindingResource::TextureView(reflection) },
            ],
        })
    }

    /// Resolves the scene, with the wet road's `reflection` added, into `targets.history[current]`, blooms it, and writes the graded frame to `view`.
    #[allow(clippy::too_many_arguments)]
    pub fn run(
        &self,
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        encoder: &mut wgpu::CommandEncoder,
        targets: &Targets,
        reflection: Option<&wgpu::TextureView>,
        current: usize,
        uniform: PostUniform,
        view: &wgpu::TextureView,
        timer: Option<&crate::timer::GpuTimer>,
    ) {
        queue.write_buffer(&self.uniform, 0, bytemuck::bytes_of(&uniform));
        let mut plain = uniform;
        plain.params[3] = 0.0;
        queue.write_buffer(&self.plain, 0, bytemuck::bytes_of(&plain));
        let black = &self.black;
        let history = &targets.history[current].view;
        let previous = &targets.history[1 - current].view;

        let resolve = self.group(device, &self.uniform, &targets.color.view, &targets.motion.view, previous, black, reflection.unwrap_or(black));
        pass(encoder, "resolve", history, &self.resolve, &resolve, true, timer.and_then(|t| t.span("post", true, false)));

        let levels = &targets.bloom;
        for (i, level) in levels.iter().enumerate() {
            let (source, uniform) = if i == 0 { (history, &self.uniform) } else { (&levels[i - 1].view, &self.plain) };
            let group = self.group(device, uniform, source, black, black, black, black);
            pass(encoder, "bloom down", &level.view, &self.down, &group, true, None);
        }
        for i in (1..levels.len()).rev() {
            let group = self.group(device, &self.plain, &levels[i].view, black, black, black, black);
            pass(encoder, "bloom up", &levels[i - 1].view, &self.up, &group, false, None);
        }

        let output = self.group(device, &self.uniform, history, black, black, &levels[0].view, black);
        pass(encoder, "output", view, &self.output, &output, true, timer.and_then(|t| t.span("post", false, true)));
    }
}

fn pass(
    encoder: &mut wgpu::CommandEncoder,
    label: &str,
    target: &wgpu::TextureView,
    pipeline: &wgpu::RenderPipeline,
    group: &wgpu::BindGroup,
    clear: bool,
    timestamp_writes: Option<wgpu::RenderPassTimestampWrites<'_>>,
) {
    let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
        label: Some(label),
        color_attachments: &[Some(wgpu::RenderPassColorAttachment {
            view: target,
            depth_slice: None,
            resolve_target: None,
            ops: wgpu::Operations {
                load: if clear { wgpu::LoadOp::Clear(wgpu::Color::BLACK) } else { wgpu::LoadOp::Load },
                store: wgpu::StoreOp::Store,
            },
        })],
        depth_stencil_attachment: None,
        timestamp_writes,
        occlusion_query_set: None,
        multiview_mask: None,
    });
    pass.set_pipeline(pipeline);
    pass.set_bind_group(0, group, &[]);
    pass.draw(0..3, 0..1);
}
