//! Zephyr's ride renderer on wgpu: WebGPU, Metal and Vulkan natively, WebGL2 in browsers without WebGPU.
//!
//! A frame: the sun's two shadow cascades, the scene in HDR at the render scale with per-pixel motion, a temporal
//! resolve that upsamples to the output (TAAU), bloom, then exposure, ACES and Zephyr World's grade.

mod ao;
mod batch;
mod climate;
mod binds;
pub mod census;
mod draw;
mod frame;
mod ghost;
mod setup;
pub mod dressing;
pub mod atmosphere;
mod ground;
mod horizon;
mod impostor;
mod impostor_shadow;
mod lights;
pub mod life;
mod lod;
pub mod mesh;
mod overlay;
pub mod pick;
pub mod portal;
mod post;
mod reflections;
pub mod retire;
pub mod scene;
mod setpieces;
mod shadow;
pub mod stats;
mod sky;
mod targets;
mod textures;
pub mod timer;
pub mod tunnel_light;
mod window;

use bytemuck::{Pod, Zeroable};
use glam::{Mat4, Vec3, Vec4, Vec4Swizzles};
use wgpu::util::DeviceExt;

use draw::Frustum;
use mesh::Material;
pub use portal::Portal;
pub use tunnel_light::Bore as TunnelBore;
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
    shadow_from_world: [[[f32; 4]; 4]; shadow::CASCADES],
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
    rider_light: [f32; 4],
    lights: [[f32; 4]; lights::RIDERS * 3],
    sky_ring: [[f32; 4]; 8],
    sky_blur: [[f32; 4]; 8],
    shadow_far: [f32; 4],
    sight: [f32; 4],
    portal: [f32; 4],
    tunnel: [f32; 4],
    tunnels: [[f32; 4]; tunnel_light::SEGMENTS * 3],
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
    /// The horizon every 45° from the sun's bearing (`sun_bearing`, radians from +x toward +z).
    pub sky_ring: [Vec3; 8],
    pub sun_bearing: f32,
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
    /// Godot's ambient energy, which scales the sky every surface reflects.
    pub reflection: f32,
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
            exposure: 0.31,
            bloom: 0.06,
            bloom_threshold: 1.5,
            shadow_strength: 1.0,
            // Zephyr World's SSAO.
            ao_radius: 1.0,
            ao_intensity: 3.4,
            ao_power: 1.8,
            sun_direction: None,
            sky_sunward: Vec3::new(1.3, 1.3, 1.3),
            sky_ring: [Vec3::new(1.15, 1.30, 1.45); 8],
            sun_bearing: 0.0,
            fog_color: Vec3::new(1.0, 1.15, 1.3),
            aerial: 0.35,
            sun_scatter: 0.22,
            air_color: Vec3::new(1.0, 0.93, 0.82),
            air_density: 0.0016,
            air_length: 160.0,
            air_anisotropy: 0.45,
            weather: Vec4::new(0.0, 1.0, 0.12, 0.0),
            wetness: 0.0,
            reflection: 0.8 * 0.88,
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
    climate: wgpu::TextureView,
}

/// A view's own frame state: its targets and temporal history. The window keeps one, gallery stills another.
#[derive(Default)]
pub struct View {
    targets: Option<Targets>,
    current: usize,
    previous: Option<(Mat4, Vec3)>,
    far_cascade: Option<Mat4>,
    adapted: f32,
}

pub struct Renderer {
    pub format: wgpu::TextureFormat,
    pub look: Look,
    /// The share of the output's size the scene renders at, 0.5–1; the temporal resolve upsamples the rest.
    pub render_scale: f32,
    /// Scales the haze and aerial perspective; the island editor thins them to see the whole island from high up.
    pub air_scale: f32,
    /// The climates' air round the camera, eased frame to frame (climate.rs).
    climate_air: climate::Air,
    /// Whether the ground cover (grass, shrubs, farms, woods) draws; off to measure what it costs.
    pub ground_cover: bool,
    /// The draw distance's share of full, 0–1 (ride_core's `DrawDistance`): the ground cover's reach multiplies by it.
    pub draw_distance: f32,
    surfaces: Vec<(Material, wgpu::RenderPipeline)>,
    /// The occluders' pipelines that dissolve out of the high camera's sight line (`common.wgsl`'s `sighted`).
    sighted: Vec<(Material, wgpu::RenderPipeline)>,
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
    /// impostors, life, ssr, lod; dshadow, dscene, cshadow and cscene for the dressing's or cover's shadows or scene
    /// alone, gscene for the ground in the scene alone, ishadow for the impostors' shadows): for measuring what each costs.
    skip: Vec<String>,
    /// From `RIDE_SPLIT`: 1 times each shadow cascade and each part of the scene pass on its own, 2 also each caster
    /// in the cascades; each part's draws are counted (`stats`). Splitting costs a little: for measuring only.
    split: u8,
    /// Zephyr World's models' pipelines, made once a scene with its assets is drawn.
    dressing: Option<dressing::Pass>,
    ground: ground::GroundCover,
    life: Option<life::Life>,
    impostors: Option<impostor::Impostors>,
    tail_lights: lights::TailLights,
    reflections: reflections::Reflections,
    targets: Option<Targets>,
    frame: u64,
    current: usize,
    previous: Option<(Mat4, Vec3)>,
    /// The far cascade as last drawn: it's redrawn every other frame, as it moves a texel at most between.
    far_cascade: Option<Mat4>,
    /// How far the camera's eye has adapted to a tunnel's dark, 0 to 1 (`tunnel_light::adapt`).
    adapted: f32,
    /// The island editor's lines, made once a scene has any.
    overlay: Option<overlay::Overlay>,
    /// Your best's ghost's pipelines, made once a dressed scene shows one.
    ghost: Option<ghost::Ghost>,
    /// A gate's window onto where it leads (`portal`), its textures made once a scene has a gate.
    window: window::Window,
}

impl Renderer {
    /// Times each pass on the GPU from now on, if the device has timestamp queries.
    /// Sets the frame count the animations' clock runs from (60 a second), to show the world at a given time.
    pub fn set_frame(&mut self, frame: u64) {
        self.frame = frame;
    }

    pub fn enable_gpu_timer(&mut self, device: &wgpu::Device, queue: &wgpu::Queue) -> bool {
        self.timer = timer::GpuTimer::new(device, queue);
        self.timer.is_some()
    }

    fn skips(&self, part: &str) -> bool {
        self.skip.iter().any(|s| s == part)
    }

    /// Which of the packed ground and scenery to draw.
    fn parts(&self) -> draw::Parts {
        draw::Parts { ground: !self.skips("ground"), scenery: !self.skips("scenery"), without_gate: None }
    }

    /// Drops the temporal history, as after a camera cut.
    pub fn cut(&mut self) {
        self.previous = None;
    }

    /// The output size the frame's targets are made for, and whether it has a history to resolve against.
    pub fn view_state(&self) -> (Option<(u32, u32)>, bool) {
        (self.targets.as_ref().map(|t| t.output), self.previous.is_some())
    }

    /// The frame count the animations' clock runs from.
    pub fn frame(&self) -> u64 {
        self.frame
    }

    /// Trades this renderer's frame state for `view`'s, so an offscreen still draws without touching the window's.
    pub fn swap_view(&mut self, view: &mut View) {
        std::mem::swap(&mut self.targets, &mut view.targets);
        std::mem::swap(&mut self.current, &mut view.current);
        std::mem::swap(&mut self.previous, &mut view.previous);
        std::mem::swap(&mut self.far_cascade, &mut view.far_cascade);
        std::mem::swap(&mut self.adapted, &mut view.adapted);
        // The world bind group points at the targets' AO.
        self.bind_group = None;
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
        let planes = climate::GPU_PLANES;
        self.land.climate = match &l.climate {
            Some(c) if c.layers.len() >= (l.width * l.height * 4) as usize * planes => {
                textures::layers(device, queue, "climate", size, &c.layers[..(l.width * l.height * 4) as usize * planes], planes as u32)
            }
            _ => textures::layers(device, queue, "no climate", (1, 1), &[0; 4 * climate::GPU_PLANES], planes as u32),
        };
        let rect = [l.min[0] - l.step * 0.5, l.min[1] - l.step * 0.5, l.width as f32 * l.step, l.height as f32 * l.step];
        queue.write_buffer(&self.land.rect, 0, bytemuck::bytes_of(&rect));
    }

    fn bind_group(&mut self, device: &wgpu::Device) -> wgpu::BindGroup {
        if self.bind_group.is_none() {
            self.window.forget_groups();
        }
        let window = self.window.targets.as_ref().map_or((&self.window.blank, &self.window.blank), |t| (&t.color.view, &t.motion.view));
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
                        wgpu::BindGroupEntry { binding: 10, resource: view(window.0) },
                        wgpu::BindGroupEntry { binding: 11, resource: view(window.1) },
                        wgpu::BindGroupEntry { binding: 12, resource: view(&self.land.climate) },
                    ],
                })
            })
            .clone()
    }
}
