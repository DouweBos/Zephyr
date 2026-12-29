//! Zephyr's ride renderer on wgpu: WebGPU, Metal and Vulkan natively, WebGL2 in browsers without WebGPU.
//!
//! A frame: the sun's two shadow cascades, the scene in HDR at the render scale with per-pixel motion, a temporal
//! resolve that upsamples to the output (TAAU), bloom, then exposure, ACES and Zephyr World's grade.

mod ao;
mod batch;
mod draw;
pub mod dressing;
pub mod atmosphere;
mod ground;
mod horizon;
mod impostor;
mod life;
pub mod mesh;
mod post;
pub mod scene;
mod shadow;
mod sky;
mod targets;
mod textures;
pub mod timer;

use bytemuck::{Pod, Zeroable};
use glam::{Mat4, Vec3, Vec4, Vec4Swizzles};
use wgpu::util::DeviceExt;

use draw::Frustum;
use mesh::Material;
pub use scene::{Camera, Scene};
use targets::{DEPTH, HDR, MOTION, Targets};

const NEAR: f32 = 0.15;
/// A camera that moves further than this between frames has cut: the history is dropped.
const CUT_METRES: f32 = 25.0;

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct Globals {
    view_proj: [[f32; 4]; 4],
    clip_from_world: [[f32; 4]; 4],
    prev_clip_from_world: [[f32; 4]; 4],
    world_from_clip: [[f32; 4]; 4],
    shadow_from_world: [[[f32; 4]; 4]; 2],
    camera: [f32; 4],
    sun: [f32; 4],
    sun_color: [f32; 4],
    ambient: [f32; 4],
    sky_zenith: [f32; 4],
    sky_horizon: [f32; 4],
    haze: [f32; 4],
    shadow: [f32; 4],
    wind: [f32; 4],
    view: [f32; 4],
    sky_sunward: [f32; 4],
    fog: [f32; 4],
    fog_params: [f32; 4],
    air: [f32; 4],
    weather: [f32; 4],
}

/// Zephyr World's look (look.gd, stylized.gd): the light, the sky, the haze and the camera's exposure.
#[derive(Clone, Copy, Debug)]
pub struct Look {
    pub sun_color: Vec3,
    pub sun_energy: f32,
    pub ambient: Vec3,
    pub sky_zenith: Vec3,
    pub sky_horizon: Vec3,
    pub haze_density: f32,
    pub haze_falloff: f32,
    pub exposure: f32,
    pub bloom: f32,
    pub bloom_threshold: f32,
    pub shadow_strength: f32,
    pub ao_radius: f32,
    pub ao_intensity: f32,
    pub ao_power: f32,
    /// Toward the key light (sun or moon) when the atmosphere moves it; otherwise the scene's sun stands.
    pub sun_direction: Option<Vec3>,
    pub sky_sunward: Vec3,
    pub fog_color: Vec3,
    pub aerial: f32,
    pub sun_scatter: f32,
    pub air_color: Vec3,
    pub air_density: f32,
    pub air_length: f32,
    pub air_anisotropy: f32,
    /// x street lamps lit, y daylight, z cloud cover, w fog.
    pub weather: Vec4,
    pub wetness: f32,
    pub rain: f32,
    /// xy downwind, z plants' sway strength, w wind speed in m/s.
    pub wind: Vec4,
    pub sky: atmosphere::SkyUniform,
}

impl Default for Look {
    fn default() -> Self {
        Self {
            sun_color: Vec3::new(1.0, 0.87, 0.72),
            // Godot scales a light's energy by π, which its BRDF then divides out.
            sun_energy: 3.1 * std::f32::consts::PI,
            ambient: Vec3::new(0.62, 0.74, 0.95) * 0.88,
            sky_zenith: Vec3::new(0.30, 0.55, 1.10),
            sky_horizon: Vec3::new(1.15, 1.30, 1.45),
            haze_density: 0.000_09,
            haze_falloff: 0.0012,
            exposure: 0.48,
            bloom: 0.06,
            bloom_threshold: 1.5,
            shadow_strength: 1.0,
            // Zephyr World's SSAO.
            ao_radius: 1.0,
            ao_intensity: 3.4,
            ao_power: 1.8,
            sun_direction: None,
            sky_sunward: Vec3::new(1.3, 1.3, 1.3),
            fog_color: Vec3::new(1.0, 1.15, 1.3),
            aerial: 0.35,
            sun_scatter: 0.22,
            air_color: Vec3::new(1.0, 0.93, 0.82),
            air_density: 0.0016,
            air_length: 160.0,
            air_anisotropy: 0.45,
            weather: Vec4::new(0.0, 1.0, 0.12, 0.0),
            wetness: 0.0,
            rain: 0.0,
            wind: Vec4::new(1.0, 0.0, 0.85, 2.5),
            sky: Default::default(),
        }
    }
}

struct Land {
    revision: u64,
    rect: wgpu::Buffer,
    cover: wgpu::TextureView,
    shore: wgpu::TextureView,
}

pub struct Renderer {
    pub format: wgpu::TextureFormat,
    pub look: Look,
    /// The share of the output's size the scene renders at, 0.5–1; the temporal resolve upsamples the rest.
    pub render_scale: f32,
    /// Whether the ground cover (grass, shrubs, farms, woods) draws; off to measure what it costs.
    pub ground_cover: bool,
    surfaces: Vec<(Material, wgpu::RenderPipeline)>,
    sky: sky::Sky,
    shadow_pipeline: wgpu::RenderPipeline,
    layout: wgpu::BindGroupLayout,
    globals: wgpu::Buffer,
    bind_group: Option<wgpu::BindGroup>,
    identity: wgpu::Buffer,
    shadows: shadow::Shadows,
    shadow_sampler: wgpu::Sampler,
    linear_clamp: wgpu::Sampler,
    linear_repeat: wgpu::Sampler,
    detail: wgpu::TextureView,
    land: Land,
    post: post::Post,
    ao: ao::Ao,
    batches: batch::Batches,
    /// GPU time per pass, once `enable_gpu_timer` finds the device can tell.
    pub timer: Option<timer::GpuTimer>,
    /// Parts left out, from `RIDE_SKIP` (a comma list of ao, shadows, dressing, scenery, ground, riders, sky, cover,
    /// impostors, life): for
    /// measuring what each costs.
    skip: Vec<String>,
    /// Zephyr World's models' pipelines, made once a scene with its assets is drawn.
    dressing: Option<dressing::Pass>,
    ground: ground::GroundCover,
    life: Option<life::Life>,
    impostors: Option<impostor::Impostors>,
    targets: Option<Targets>,
    frame: u64,
    current: usize,
    previous: Option<(Mat4, Vec3)>,
}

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
        ]
        .join("\n");
        let surfaces_module = module("surfaces", &surfaces_source);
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
                let p = scene_pipeline(m.entry_point(), &surfaces_module, "vs_main", m.entry_point(), &buffers, true, wgpu::CompareFunction::Greater);
                (m, p)
            })
            .collect();
        let ground = ground::GroundCover::new(device, queue, &layout, &pipeline_layout, &ground_module, &targets);
        let sky = sky::Sky::new(device, queue, &layout, common);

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
            ground_cover: true,
            surfaces,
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
            dressing: None,
            life: None,
            impostors: None,
            ground,
            targets: None,
            frame: 0,
            current: 0,
            previous: None,
        }
    }

    /// Times each pass on the GPU from now on, if the device has timestamp queries.
    pub fn enable_gpu_timer(&mut self, device: &wgpu::Device, queue: &wgpu::Queue) -> bool {
        self.timer = timer::GpuTimer::new(device, queue);
        self.timer.is_some()
    }

    fn skips(&self, part: &str) -> bool {
        self.skip.iter().any(|s| s == part)
    }

    /// Which of the packed ground and scenery to draw.
    fn parts(&self) -> draw::Parts {
        draw::Parts { ground: !self.skips("ground"), scenery: !self.skips("scenery") }
    }

    /// Drops the temporal history, as after a camera cut.
    pub fn cut(&mut self) {
        self.previous = None;
    }

    fn update_land(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, scene: &Scene) {
        if self.land.revision == scene.land_revision {
            return;
        }
        self.land.revision = scene.land_revision;
        self.bind_group = None;
        let Some(l) = &scene.land_cover else { return };
        let size = (l.width, l.height);
        if l.width == 0 || l.height == 0 || l.texels.len() < (l.width * l.height * 4) as usize {
            return;
        }
        self.land.cover = textures::rgba8(device, queue, "land cover", size, &l.texels);
        if let Some(shore) = &l.shore {
            self.land.shore = textures::rgba8(device, queue, "lakeshore", size, shore);
        }
        let rect = [l.min[0] - l.step * 0.5, l.min[1] - l.step * 0.5, l.width as f32 * l.step, l.height as f32 * l.step];
        queue.write_buffer(&self.land.rect, 0, bytemuck::bytes_of(&rect));
    }

    fn bind_group(&mut self, device: &wgpu::Device) -> wgpu::BindGroup {
        self.bind_group
            .get_or_insert_with(|| {
                let view = wgpu::BindingResource::TextureView;
                device.create_bind_group(&wgpu::BindGroupDescriptor {
                    label: Some("world"),
                    layout: &self.layout,
                    entries: &[
                        wgpu::BindGroupEntry { binding: 0, resource: self.globals.as_entire_binding() },
                        wgpu::BindGroupEntry { binding: 1, resource: view(&self.shadows.array) },
                        wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(&self.shadow_sampler) },
                        wgpu::BindGroupEntry { binding: 3, resource: view(&self.land.cover) },
                        wgpu::BindGroupEntry { binding: 4, resource: view(&self.land.shore) },
                        wgpu::BindGroupEntry { binding: 5, resource: wgpu::BindingResource::Sampler(&self.linear_clamp) },
                        wgpu::BindGroupEntry { binding: 6, resource: view(&self.detail) },
                        wgpu::BindGroupEntry { binding: 7, resource: wgpu::BindingResource::Sampler(&self.linear_repeat) },
                        wgpu::BindGroupEntry { binding: 8, resource: self.land.rect.as_entire_binding() },
                        wgpu::BindGroupEntry { binding: 9, resource: view(&self.targets.as_ref().unwrap().ao.view) },
                    ],
                })
            })
            .clone()
    }

    /// Draws the scene into `view`, a texture of `size` in this renderer's format.
    pub fn render(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, scene: &Scene, view: &wgpu::TextureView, size: (u32, u32)) {
        let scale = self.render_scale.clamp(0.5, 1.0);
        let render = (((size.0 as f32 * scale).round() as u32).max(1), ((size.1 as f32 * scale).round() as u32).max(1));
        if self.targets.as_ref().map(|t| (t.render, t.output)) != Some((render, size)) {
            self.targets = Some(Targets::new(device, render, size));
            self.previous = None;
            self.bind_group = None;
        }
        self.update_land(device, queue, scene);
        let bind_group = self.bind_group(device);

        let aspect = size.0 as f32 / size.1.max(1) as f32;
        let fov = scene.camera.field_of_view.to_radians();
        let projection = glam::camera::rh::proj::directx::perspective_infinite_reverse(fov, aspect, NEAR);
        let eye = scene.camera.transform.w_axis.xyz();
        let clip_from_world = projection * scene.camera.transform.inverse();
        let jitter = halton(self.frame % 8 + 1);
        let offset = Vec3::new(jitter.0 * 2.0 / render.0 as f32, -jitter.1 * 2.0 / render.1 as f32, 0.0);
        let jittered = Mat4::from_translation(offset) * clip_from_world;
        let cut = self.previous.is_none_or(|(_, e)| e.distance(eye) > CUT_METRES);
        let previous = match self.previous {
            Some((m, _)) if !cut => m,
            _ => clip_from_world,
        };
        self.previous = Some((clip_from_world, eye));

        // The hour and weather from the link, or the afternoon Zephyr World starts on.
        self.look = atmosphere::look(&scene.atmosphere.clone().unwrap_or_else(|| atmosphere::afternoon(scene.sun)));
        let look = self.look;
        let sun = look.sun_direction.unwrap_or(scene.sun);
        let cascades = shadow::cascades(scene.camera.transform, fov, aspect, sun);
        let globals = Globals {
            view_proj: jittered.to_cols_array_2d(),
            clip_from_world: clip_from_world.to_cols_array_2d(),
            prev_clip_from_world: previous.to_cols_array_2d(),
            world_from_clip: clip_from_world.inverse().to_cols_array_2d(),
            shadow_from_world: cascades.map(|m| m.to_cols_array_2d()),
            camera: eye.extend(scene.sea_level).to_array(),
            sun: sun.extend(look.sun_energy).to_array(),
            sun_color: look.sun_color.extend(self.frame as f32 / 60.0).to_array(),
            ambient: look.ambient.extend(look.exposure).to_array(),
            sky_zenith: look.sky_zenith.extend(1.0).to_array(),
            sky_horizon: look.sky_horizon.extend(1.0).to_array(),
            haze: [look.haze_density, look.haze_falloff, look.wetness, look.rain],
            shadow: [shadow::SPLITS[0], shadow::SPLITS[1], 1.0 / shadow::SIZE as f32, look.shadow_strength],
            wind: [look.wind.x, look.wind.y, look.wind.z, self.frame as f32 / 60.0],
            view: [render.0 as f32, render.1 as f32, jitter.0, jitter.1],
            sky_sunward: look.sky_sunward.extend(0.0).to_array(),
            fog: look.fog_color.extend(look.aerial).to_array(),
            fog_params: [look.sun_scatter, look.air_density, look.air_length, look.air_anisotropy],
            air: look.air_color.extend(0.0).to_array(),
            weather: look.weather.to_array(),
        };
        let mut sky = look.sky;
        let [dx, dy] = atmosphere::drift(&look, self.frame as f32 / 60.0);
        sky.drift[0] = dx;
        sky.drift[1] = dy;
        sky.drift[2] = fov / render.1 as f32;
        sky.moon_light[3] = (self.frame % 64) as f32;
        queue.write_buffer(&self.sky.uniform, 0, bytemuck::bytes_of(&sky));
        queue.write_buffer(&self.globals, 0, bytemuck::bytes_of(&globals));
        for (buffer, m) in self.shadows.uniforms.iter().zip(&cascades) {
            queue.write_buffer(buffer, 0, bytemuck::bytes_of(&m.to_cols_array_2d()));
        }

        let mut encoder = device.create_command_encoder(&Default::default());
        if let Some(t) = self.targets.as_mut().filter(|t| t.fresh) {
            ao::Ao::clear(&mut encoder, &t.ao.view);
            t.fresh = false;
        }
        if let (None, Some(d)) = (&self.dressing, &scene.dressing) {
            let common = include_str!("shaders/common.wgsl");
            self.dressing = Some(dressing::Pass::new(device, &self.layout, &self.shadows.layout, &d.layouts, common));
        }
        if let (None, Some(d)) = (&self.life, &scene.dressing) {
            let targets = [HDR, MOTION].map(|format| Some(wgpu::ColorTargetState { format, blend: None, write_mask: wgpu::ColorWrites::ALL }));
            let common = include_str!("shaders/common.wgsl");
            self.life = Some(life::Life::new(device, &self.layout, &self.shadows.layout, common, &targets, &d.library));
        }
        if let Some(life) = &mut self.life {
            life.update(device, queue, scene);
        }
        if let (None, Some(d)) = (&self.impostors, &scene.dressing) {
            let targets = [HDR, MOTION].map(|format| Some(wgpu::ColorTargetState { format, blend: None, write_mask: wgpu::ColorWrites::ALL }));
            let common = include_str!("shaders/common.wgsl");
            self.impostors = Some(impostor::Impostors::new(device, queue, d, &self.layout, common, &targets));
        }
        if let Some(impostors) = &mut self.impostors {
            impostors.update(device, &scene.ground);
        }
        self.batches.update(device, &mut encoder, scene);
        if let Some(t) = &self.timer {
            t.reset();
        }
        let (mut ground_draws, mut ground_shadows) = (Vec::new(), Vec::new());
        if self.ground_cover {
            self.ground.update(device, &scene.ground, &ground::TreeModels::new(scene), eye);
            self.ground.extend_draws(scene, eye, true, &mut ground_shadows);
            self.ground.extend_draws(scene, eye, false, &mut ground_draws);
        }
        ground_draws.sort_by_key(|d| d.mesh.material);
        for (i, light) in cascades.iter().enumerate() {
            let frustum = Frustum::new(*light);
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("shadow"),
                color_attachments: &[],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &self.shadows.layers[i],
                    depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Store }),
                    stencil_ops: None,
                }),
                timestamp_writes: self.timer.as_ref().and_then(|t| t.span("shadows", i == 0, i + 1 == shadow::CASCADES)),
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_pipeline(&self.shadow_pipeline);
            pass.set_bind_group(0, &self.shadows.bind_groups[i], &[]);
            if self.skips("shadows") {
                continue;
            }
            let casts = |_: &mut wgpu::RenderPass<'_>, m: Material| m.casts();
            draw::batches(&mut pass, scene, &self.batches, &self.identity, &frustum, self.parts(), casts);
            if !self.skips("riders") {
                draw::riders(&mut pass, scene, casts);
            }
            if !self.skips("cover") {
                for d in ground_shadows.iter().filter(|d| d.mesh.material.casts() && frustum.sees(d.min, d.max)) {
                    d.issue(&mut pass);
                }
            }
            if let Some(dressing) = self.dressing.as_ref().filter(|_| !self.skips("dressing")) {
                dressing.shadow(&mut pass, scene, &self.ground.trees(eye, true), &self.shadows.bind_groups[i], &|a, b| frustum.sees(a, b));
            }
            if let Some(life) = self.life.as_ref().filter(|_| !self.skips("life")) {
                life.shadow(&mut pass, &self.shadows.bind_groups[i], eye, &|a, b| frustum.sees(a, b));
            }
        }

        self.sky.march(device, &mut encoder, &bind_group, render, self.timer.as_ref());
        let targets = self.targets.as_ref().unwrap();
        {
            let frustum = Frustum::new(clip_from_world);
            let attachment = |view| {
                Some(wgpu::RenderPassColorAttachment {
                    view,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT), store: wgpu::StoreOp::Store },
                })
            };
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("scene"),
                color_attachments: &[attachment(&targets.color.view), attachment(&targets.motion.view)],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &targets.depth.view,
                    depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(0.0), store: wgpu::StoreOp::Store }),
                    stencil_ops: None,
                }),
                timestamp_writes: self.timer.as_ref().and_then(|t| t.pass("scene")),
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_bind_group(0, &bind_group, &[]);
            let surfaces = &self.surfaces;
            let select = |pass: &mut wgpu::RenderPass<'_>, m: Material| {
                let (_, pipeline) = surfaces.iter().find(|(s, _)| *s == m).unwrap();
                pass.set_pipeline(pipeline);
                true
            };
            draw::batches(&mut pass, scene, &self.batches, &self.identity, &frustum, self.parts(), select);
            if !self.skips("riders") {
                draw::riders(&mut pass, scene, select);
            }
            if let Some(dressing) = self.dressing.as_ref().filter(|_| !self.skips("dressing")) {
                dressing.draw(&mut pass, scene, &self.ground.trees(eye, false), &|a, b| frustum.sees(a, b));
            }
            if self.ground_cover && !self.skips("cover") {
                let mut bound = None;
                for d in ground_draws.iter().filter(|d| frustum.sees(d.min, d.max)) {
                    if bound != Some(d.mesh.material) {
                        bound = Some(d.mesh.material);
                        select(&mut pass, d.mesh.material);
                    }
                    d.issue(&mut pass);
                }
                self.ground.draw(&mut pass, scene, eye, &|min, max| frustum.sees(min, max));
            }
            if let Some(impostors) = self.impostors.as_ref().filter(|_| !self.skips("impostors")) {
                let woods = self.ground.trees(eye, false);
                let groups = scene.tiles.values().flat_map(|t| &t.trees).chain(woods.into_iter());
                impostors.draw(&mut pass, groups, eye, &|min, max| frustum.sees(min, max));
            }
            if let Some(life) = self.life.as_ref().filter(|_| !self.skips("life")) {
                pass.set_bind_group(0, &bind_group, &[]);
                life.draw(&mut pass, eye, &|min, max| frustum.sees(min, max));
            }
            // The sky last, only where nothing was drawn, so its cloud march runs on sky pixels alone.
            if !self.skips("sky") {
                self.sky.draw(&mut pass);
            }
        }

        let view_projection = Mat4::from_translation(offset) * projection;
        if !self.skips("ao") {
            self.ao.run(
            device,
            queue,
            &mut encoder,
            view_projection,
            &targets.depth.view,
            targets.render,
            &targets.ao.view,
            targets.ao_size,
            [look.ao_radius, look.ao_intensity, look.ao_power, (self.frame % 64) as f32],
            self.timer.as_ref(),
            );
        }
        let uniform = post::PostUniform {
            sizes: [render.0 as f32, render.1 as f32, size.0 as f32, size.1 as f32],
            params: [if cut { 0.0 } else { 0.9 }, look.exposure, look.bloom, look.bloom_threshold],
            jitter: [jitter.0, jitter.1, 0.0, 0.0],
            weather: [look.rain, look.weather.y, self.frame as f32 / 60.0, look.wind.x * look.wind.w],
        };
        self.post.run(device, queue, &mut encoder, targets, self.current, uniform, view, self.timer.as_ref());
        if let Some(t) = &self.timer {
            t.resolve(&mut encoder);
        }
        queue.submit([encoder.finish()]);
        self.current = 1 - self.current;
        self.frame += 1;
    }
}

/// The Halton (2, 3) sequence, centred on the pixel: the jitter the temporal resolve accumulates over.
fn halton(i: u64) -> (f32, f32) {
    let radical = |mut i: u64, base: u64| {
        let (mut f, mut r) = (1.0f32, 0.0f32);
        while i > 0 {
            f /= base as f32;
            r += f * (i % base) as f32;
            i /= base;
        }
        r
    };
    (radical(i, 2) - 0.5, radical(i, 3) - 0.5)
}
