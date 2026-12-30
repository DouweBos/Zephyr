//! Riders' lights at dusk and night (atmosphere.gd's `_rider_lights`): a white front light throwing its beam down the
//! road, and a red rear light that only glows, drawn as a small bright disc the bloom spreads.

use glam::{Mat4, Vec3, Vec4Swizzles};

use crate::scene::Scene;
use crate::targets::{DEPTH, HDR, MOTION};

/// The riders nearest the camera whose lights are drawn; Godot lights every rider, but beams further off can't be seen.
pub const RIDERS: usize = 8;
/// Where the front light sits on the frame and its tilt down the road, and the rear light's lens (atmosphere.gd).
const FRONT: Vec3 = Vec3::new(0.0, 0.98, -0.78);
const FRONT_TILT: f32 = -9.0;
const REAR: Vec3 = Vec3::new(0.0, 0.78, 0.38);
/// The front light's energy at full dark, and the rear lens' colour, raised with the lights (Godot's albedo past 1).
/// Lamps further from the eye than this light nothing a rider could see from where they are.
const REACH: f32 = 80.0;
const FRONT_ENERGY: f32 = 3.5;
const REAR_COLOR: Vec3 = Vec3::new(1.0, 0.05, 0.03);

/// The lights' share of the globals: x riders lit, y the front light's energy; then per rider its front light's
/// position, its direction, and the rear lens' position with w its glow.
pub struct RiderLights {
    pub header: [f32; 4],
    pub lights: [[f32; 4]; RIDERS * 3],
}

fn srgb_to_linear(v: f32) -> f32 {
    if v < 0.04045 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) }
}

/// The nearest riders' lights, on while the atmosphere's lamps are (`lit`, its weather.x) past 5%.
pub fn gather(scene: &Scene, eye: Vec3, lit: f32) -> RiderLights {
    let mut out = RiderLights { header: [0.0; 4], lights: [[0.0; 4]; RIDERS * 3] };
    if lit <= 0.05 {
        return out;
    }
    let mut frames: Vec<(f32, Mat4)> = scene
        .riders
        .iter()
        .flatten()
        .filter_map(|r| r.pieces.first())
        .map(|p| (p.place.w_axis.xyz().distance_squared(eye), p.place))
        .filter(|(d, _)| *d < REACH * REACH)
        .collect();
    frames.sort_by(|a, b| a.0.total_cmp(&b.0));
    let (s, c) = FRONT_TILT.to_radians().sin_cos();
    let beam = Vec3::new(0.0, s, -c);
    // Godot's albedo colour is sRGB, converted per channel even past 1, then drawn unshaded.
    let rear = REAR_COLOR * (1.0 + 5.0 * lit);
    let glow = Vec3::new(srgb_to_linear(rear.x), srgb_to_linear(rear.y), srgb_to_linear(rear.z));
    let count = frames.len().min(RIDERS);
    for (i, (_, m)) in frames.iter().take(count).enumerate() {
        out.lights[i * 3] = m.transform_point3(FRONT).extend(0.0).to_array();
        out.lights[i * 3 + 1] = m.transform_vector3(beam).normalize_or(Vec3::NEG_Z).extend(0.0).to_array();
        out.lights[i * 3 + 2] = m.transform_point3(REAR).extend(glow.x).to_array();
    }
    out.header = [count as f32, FRONT_ENERGY * lit, glow.y, glow.z];
    out
}

/// The rear lights' glow: one camera-facing disc per lit rider, over what's drawn, never hiding it.
pub struct TailLights {
    pipeline: wgpu::RenderPipeline,
}

impl TailLights {
    pub fn new(device: &wgpu::Device, layout: &wgpu::PipelineLayout, common: &str) -> Self {
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("tail lights"),
            source: wgpu::ShaderSource::Wgsl(format!("{common}\n{}", include_str!("shaders/lights.wgsl")).into()),
        });
        let targets = [HDR, MOTION].map(|format| Some(wgpu::ColorTargetState { format, blend: None, write_mask: wgpu::ColorWrites::ALL }));
        let pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("tail lights"),
            layout: Some(layout),
            vertex: wgpu::VertexState { module: &module, entry_point: Some("vs_tail"), compilation_options: Default::default(), buffers: &[] },
            primitive: Default::default(),
            depth_stencil: Some(wgpu::DepthStencilState {
                format: DEPTH,
                depth_write_enabled: Some(false),
                depth_compare: Some(wgpu::CompareFunction::Greater),
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            fragment: Some(wgpu::FragmentState {
                module: &module,
                entry_point: Some("fs_tail"),
                compilation_options: Default::default(),
                targets: &targets,
            }),
            multiview_mask: None,
            cache: None,
        });
        Self { pipeline }
    }

    /// Draws `count` riders' rear lights; the scene pass's world bind group must be set.
    pub fn draw(&self, pass: &mut wgpu::RenderPass<'_>, count: u32) {
        if count > 0 {
            pass.set_pipeline(&self.pipeline);
            pass.draw(0..6, 0..count);
        }
    }
}
