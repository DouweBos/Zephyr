//! Building the renderer: shader modules, pipelines, the world bind group's layout and the shared textures.

use super::*;

fn layout_entry(binding: u32, ty: wgpu::BindingType) -> wgpu::BindGroupLayoutEntry {
    wgpu::BindGroupLayoutEntry { binding, visibility: wgpu::ShaderStages::VERTEX_FRAGMENT, ty, count: None }
}

fn uniform() -> wgpu::BindingType {
    wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, has_dynamic_offset: false, min_binding_size: None }
}

fn texture(view_dimension: wgpu::TextureViewDimension, sample_type: wgpu::TextureSampleType) -> wgpu::BindingType {
    wgpu::BindingType::Texture { sample_type, view_dimension, multisampled: false }
}

impl Renderer {
    /// `format` is what it draws into: a surface's or an offscreen texture's, ideally sRGB.
    pub fn new(device: &wgpu::Device, queue: &wgpu::Queue, format: wgpu::TextureFormat) -> Self {
        let common = include_str!("shaders/common.wgsl");
        let module = |label, source: &str| {
            device.create_shader_module(wgpu::ShaderModuleDescriptor {
                label: Some(label),
                source: wgpu::ShaderSource::Wgsl(format!("{common}\n{source}").into()),
            })
        };
        let surfaces_source = [
            include_str!("shaders/paint.wgsl"),
            include_str!("shaders/terrain.wgsl"),
            include_str!("shaders/road.wgsl"),
            include_str!("shaders/water.wgsl"),
            include_str!("shaders/surfaces.wgsl"),
            include_str!("shaders/veil.wgsl"),
            include_str!("shaders/tunnel.wgsl"),
        ]
        .join("\n");
        let surfaces_module = module("surfaces", &format!("const SIGHTED: bool = false;\n{surfaces_source}"));
        let sighted_module = module("sighted surfaces", &format!("const SIGHTED: bool = true;\n{surfaces_source}"));
        let ground_module = module("ground", include_str!("shaders/ground.wgsl"));
        let float = wgpu::TextureSampleType::Float { filterable: true };
        let d2 = wgpu::TextureViewDimension::D2;
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("world"),
            entries: &[
                layout_entry(0, uniform()),
                layout_entry(1, texture(wgpu::TextureViewDimension::D2Array, wgpu::TextureSampleType::Depth)),
                layout_entry(2, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Comparison)),
                layout_entry(3, texture(d2, float)),
                layout_entry(4, texture(d2, float)),
                layout_entry(5, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering)),
                layout_entry(6, texture(d2, float)),
                layout_entry(7, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering)),
                layout_entry(8, uniform()),
                layout_entry(9, texture(d2, float)),
                // A gate's window and its motion, which only the veil reads (veil.wgsl).
                layout_entry(10, texture(d2, float)),
                layout_entry(11, texture(d2, float)),
                // The climates' palette planes (aeolia-climates.md), which the terrain repaints from.
                layout_entry(12, texture(wgpu::TextureViewDimension::D2Array, float)),
            ],
        });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("world"),
            bind_group_layouts: &[Some(&layout)],
            immediate_size: 0,
        });
        let targets = [
            Some(wgpu::ColorTargetState { format: HDR, blend: None, write_mask: wgpu::ColorWrites::ALL }),
            Some(wgpu::ColorTargetState { format: MOTION, blend: None, write_mask: wgpu::ColorWrites::ALL }),
        ];
        let buffers = [Some(mesh::Vertex::layout()), Some(mesh::Instance::layout())];
        let scene_pipeline = |label: &str, module: &wgpu::ShaderModule, vs, fs, buffers: &[_], write, compare| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(&pipeline_layout),
                vertex: wgpu::VertexState { module, entry_point: Some(vs), compilation_options: Default::default(), buffers },
                // Scenery parts are often single-sided cards (leaves, flags), so both faces draw.
                primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
                depth_stencil: Some(wgpu::DepthStencilState {
                    format: DEPTH,
                    depth_write_enabled: Some(write),
                    depth_compare: Some(compare),
                    stencil: Default::default(),
                    bias: Default::default(),
                }),
                multisample: Default::default(),
                fragment: Some(wgpu::FragmentState {
                    module,
                    entry_point: Some(fs),
                    compilation_options: Default::default(),
                    targets: &targets,
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        // Reversed depth with an infinite far plane keeps precision from the bars to the horizon.
        let surfaces = Material::ALL
            .iter()
            .map(|&m| {
                let p = scene_pipeline(m.entry_point(), &surfaces_module, m.vertex_entry(), m.entry_point(), &buffers, true, wgpu::CompareFunction::Greater);
                (m, p)
            })
            .collect();
        let sighted = Material::ALL
            .iter()
            .filter(|m| m.occludes())
            .map(|&m| {
                let label = format!("sighted {}", m.entry_point());
                let p = scene_pipeline(&label, &sighted_module, m.vertex_entry(), m.entry_point(), &buffers, true, wgpu::CompareFunction::Greater);
                (m, p)
            })
            .collect();
        let ground = ground::GroundCover::new(device, queue, &layout, &pipeline_layout, &ground_module, &targets);
        let sky = sky::Sky::new(device, queue, &layout, common);
        // Built now, under the loading card, so a gate's window opening mid-ride costs no shader build; the web draws none.
        #[cfg(not(target_arch = "wasm32"))]
        let window_sky = Some(sky::Sky::new(device, queue, &layout, common));
        #[cfg(target_arch = "wasm32")]
        let window_sky = None;
        let tail_lights = lights::TailLights::new(device, &pipeline_layout, common);
        let reflections = reflections::Reflections::new(device, &layout, common);

        let shadows = shadow::Shadows::new(device);
        let shadow_module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("shadow"),
            source: wgpu::ShaderSource::Wgsl(include_str!("shaders/shadow.wgsl").into()),
        });
        let shadow_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("shadow"),
            bind_group_layouts: &[Some(&shadows.layout)],
            immediate_size: 0,
        });
        let shadow_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("shadow"),
            layout: Some(&shadow_layout),
            vertex: wgpu::VertexState {
                module: &shadow_module,
                entry_point: Some("vs_shadow"),
                compilation_options: Default::default(),
                buffers: &buffers,
            },
            primitive: wgpu::PrimitiveState { cull_mode: None, ..Default::default() },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: DEPTH,
                depth_write_enabled: Some(true),
                depth_compare: Some(wgpu::CompareFunction::LessEqual),
                stencil: Default::default(),
                bias: wgpu::DepthBiasState { constant: 2, slope_scale: 2.0, clamp: 0.0 },
            }),
            multisample: Default::default(),
            fragment: None,
            multiview_mask: None,
            cache: None,
        });

        let globals = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("globals"),
            size: size_of::<Globals>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let identity = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("identity"),
            contents: bytemuck::bytes_of(&mesh::Instance::IDENTITY),
            usage: wgpu::BufferUsages::VERTEX,
        });
        let land = Land {
            revision: 0,
            rect: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("land rect"),
                contents: bytemuck::bytes_of(&[0.0f32, 0.0, 1.0, 1.0]),
                usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            }),
            cover: textures::black(device, queue),
            shore: textures::black(device, queue),
            climate: textures::layers(device, queue, "no climate", (1, 1), &[0; 4 * climate::GPU_PLANES], climate::GPU_PLANES as u32),
        };
        let sampler = |address_mode, compare| {
            device.create_sampler(&wgpu::SamplerDescriptor {
                address_mode_u: address_mode,
                address_mode_v: address_mode,
                mag_filter: wgpu::FilterMode::Linear,
                min_filter: wgpu::FilterMode::Linear,
                compare,
                ..Default::default()
            })
        };
        Self {
            format,
            look: Look::default(),
            render_scale: 1.0,
            air_scale: 1.0,
            climate_air: Default::default(),
            ground_cover: true,
            draw_distance: 1.0,
            surfaces,
            sighted,
            sky,
            shadow_pipeline,
            layout,
            globals,
            bind_group: None,
            identity,
            shadows,
            shadow_sampler: sampler(wgpu::AddressMode::ClampToEdge, Some(wgpu::CompareFunction::LessEqual)),
            linear_clamp: sampler(wgpu::AddressMode::ClampToEdge, None),
            linear_repeat: sampler(wgpu::AddressMode::Repeat, None),
            detail: textures::detail(device, queue),
            land,
            post: post::Post::new(device, queue, format),
            ao: ao::Ao::new(device),
            batches: batch::Batches::default(),
            timer: None,
            skip: std::env::var("RIDE_SKIP").map(|s| s.split(',').map(str::to_owned).collect()).unwrap_or_default(),
            split: std::env::var("RIDE_SPLIT").ok().and_then(|s| s.parse().ok()).unwrap_or(0),
            dressing: None,
            life: None,
            impostors: None,
            tail_lights,
            reflections,
            ground,
            targets: None,
            frame: 0,
            current: 0,
            previous: None,
            far_cascade: None,
            adapted: 0.0,
            overlay: None,
            ghost: None,
            window: window::Window::new(device, queue, window_sky),
        }
    }
}
