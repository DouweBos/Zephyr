//! The sun's shadow in three cascades: a tight one of only the riders round the rider nearest the camera, drawn every
//! frame so their and their bikes' shadows stay crisp and keep up with them from any camera, laid over the scene's own
//! two: one over the road just ahead, a wider one out to where shadows fade.

use glam::{Mat4, Vec3, Vec4Swizzles};

use crate::targets::DEPTH;

pub const SIZE: u32 = 2048;
pub const CASCADES: usize = 3;
/// The riders' own cascade round the nearest rider, drawn with nothing else and laid over the scene's (`SCENE`, `FAR`).
pub const RIDERS: usize = 0;
/// How far round the nearest rider the riders' cascade reaches, metres: a bunch about them.
pub const RIDERS_RADIUS_M: f32 = 20.0;
pub const SCENE: usize = 1;
/// The widest cascade, reused every other frame.
pub const FAR: usize = CASCADES - 1;
/// Where each cascade ends, in metres from the eye.
pub const SPLITS: [f32; CASCADES] = [14.0, 30.0, 150.0];

pub struct Shadows {
    #[allow(dead_code)]
    pub texture: wgpu::Texture,
    pub array: wgpu::TextureView,
    pub layers: [wgpu::TextureView; CASCADES],
    pub uniforms: [wgpu::Buffer; CASCADES],
    pub bind_groups: [wgpu::BindGroup; CASCADES],
    pub layout: wgpu::BindGroupLayout,
}

impl Shadows {
    pub fn new(device: &wgpu::Device) -> Self {
        let texture = device.create_texture(&wgpu::TextureDescriptor {
            label: Some("shadows"),
            size: wgpu::Extent3d { width: SIZE, height: SIZE, depth_or_array_layers: CASCADES as u32 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: DEPTH,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
            texture_binding_view_dimension: Some(wgpu::TextureViewDimension::D2Array),
        });
        let array = texture.create_view(&wgpu::TextureViewDescriptor {
            dimension: Some(wgpu::TextureViewDimension::D2Array),
            ..Default::default()
        });
        let layers = std::array::from_fn(|i| {
            texture.create_view(&wgpu::TextureViewDescriptor {
                dimension: Some(wgpu::TextureViewDimension::D2),
                base_array_layer: i as u32,
                array_layer_count: Some(1),
                ..Default::default()
            })
        });
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("shadow"),
            entries: &[wgpu::BindGroupLayoutEntry {
                binding: 0,
                visibility: wgpu::ShaderStages::VERTEX,
                ty: wgpu::BindingType::Buffer {
                    ty: wgpu::BufferBindingType::Uniform,
                    has_dynamic_offset: false,
                    min_binding_size: None,
                },
                count: None,
            }],
        });
        let uniforms: [wgpu::Buffer; CASCADES] = std::array::from_fn(|_| {
            device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("cascade"),
                size: 64,
                usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            })
        });
        let bind_groups = std::array::from_fn(|i| {
            device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("cascade"),
                layout: &layout,
                entries: &[wgpu::BindGroupEntry { binding: 0, resource: uniforms[i].as_entire_binding() }],
            })
        });
        Self { texture, array, layers, uniforms, bind_groups, layout }
    }
}

/// Whether the riders' cascade `light` holds a rider at `at` with room round them for their shadow, so the scene's
/// cascades leave them out and the shadow they cast is only ever this frame's.
pub fn holds(light: Mat4, at: Vec3) -> bool {
    let p = light.project_point3(at);
    p.x.abs() < 0.75 && p.y.abs() < 0.75
}

/// The width in metres of one of cascade `light`'s texels: its box is 2 / (the clip x row's length) across.
pub fn texel(light: Mat4) -> f32 {
    2.0 / (light.row(0).truncate().length() * SIZE as f32)
}

/// Each cascade's light-from-world matrix: an orthographic box round the slice of the view it covers (the riders' round
/// `focus`, the nearest rider, when there is one), snapped to whole texels so shadow edges don't crawl as the camera moves.
/// `start` metres of empty air come first (the drone's view down to the ground), so the splits begin past it.
pub fn cascades(camera: Mat4, fov_y: f32, aspect: f32, sun: Vec3, start: f32, focus: Option<Vec3>) -> [Mat4; CASCADES] {
    let eye = camera.w_axis.xyz();
    let forward = -camera.z_axis.xyz().normalize();
    let tan_y = (fov_y * 0.5).tan();
    let tan_d = tan_y * (1.0 + aspect * aspect).sqrt();
    let mut near = start;
    std::array::from_fn(|i| {
        let far = start + SPLITS[i];
        // The riders' cascade sits inside the scene's first, which covers the view from the eye too.
        if i == SCENE {
            near = start;
        }
        // The bounding sphere of the frustum slice: stable under rotation, so the box never changes size.
        let mid = (near + far) * 0.5;
        let centre_depth = (mid + (far * far - near * near) * tan_d * tan_d / (2.0 * (far - near)).max(1e-3)).min(far);
        let mut centre = eye + forward * centre_depth;
        // The far cascade is reused for a frame, so it reaches a couple of metres past its slice.
        let margin = if i == FAR { 2.0 } else { 0.0 };
        let mut radius = ((far - centre_depth).powi(2) + (far * tan_d).powi(2)).sqrt().max(1.0) + margin;
        if let (RIDERS, Some(focus)) = (i, focus) {
            (centre, radius) = (focus, RIDERS_RADIUS_M);
        }
        near = far;
        let up = if sun.y.abs() > 0.99 { Vec3::Z } else { Vec3::Y };
        let view = glam::camera::rh::view::look_at_mat4(centre + sun * radius * 4.0, centre, up);
        // Snap the box's centre to the texel grid in light space.
        let texel = radius * 2.0 / SIZE as f32;
        let origin = view.transform_point3(Vec3::ZERO);
        let snapped = (origin / texel).round() * texel;
        let view = Mat4::from_translation(snapped - origin) * view;
        // Reversed depth is for the camera; the shadow map keeps the usual 0 near, 1 far.
        let projection = glam::camera::rh::proj::directx::orthographic(-radius, radius, -radius, radius, 0.0, radius * 8.0);
        projection * view
    })
}

#[cfg(test)]
mod texel_tests {
    use super::*;

    #[test]
    fn the_riders_cascade_texel_spans_its_box_over_the_map() {
        let c = cascades(Mat4::IDENTITY, 0.8, 1.7, Vec3::new(0.3, 0.8, 0.2).normalize(), 0.0, Some(Vec3::new(0.0, 0.0, -5.0)));
        assert!((texel(c[RIDERS]) - RIDERS_RADIUS_M * 2.0 / SIZE as f32).abs() < 1e-5);
        assert!(texel(c[FAR]) > texel(c[SCENE]));
    }
}
