//! Zephyr World's materials for its own models: a small uniform of colours and switches, two textures and a sampler
//! (group 1), and for skinned bodies their joints (group 2). Uniforms and textures only, so WebGL2 draws them too.

use bytemuck::{Pod, Zeroable};
use wgpu::util::DeviceExt;

/// Joints a body can have: the MakeHuman racers have 53. 64 matrices is 4 KB, well inside WebGL2's uniform blocks.
pub const MAX_JOINTS: usize = 64;

/// What a material's shader does, in `base.w`.
#[derive(Clone, Copy)]
pub enum Mode {
    Plain = 0,
    Kit = 1,
    Skin = 2,
    Hair = 3,
    Cutout = 4,
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable, Default)]
pub struct Params {
    /// rgb colour (linear), w the mode.
    pub base: [f32; 4],
    /// The kit's accent, w its design.
    pub accent: [f32; 4],
    /// The kit's third colour, w roughness.
    pub third: [f32; 4],
    /// The bibs under the jersey's hem, w the alpha cut.
    pub shorts: [f32; 4],
    /// Trees: drawn from x to y metres, crossing over in bands z deep; w the sway height.
    pub lod: [f32; 4],
    /// Trees: the crown's axis from and to (model metres), w flags: 1 crown cards, 2 shrub, 4 bibs.
    pub column: [f32; 4],
    /// x specular, y stubble, z metallic.
    pub extra: [f32; 4],
    pub stubble: [f32; 4],
}

pub const CROWN: u32 = 1;
pub const SHRUB: u32 = 2;
pub const BIBS: u32 = 4;

pub fn linear(c: [f32; 3]) -> [f32; 3] {
    c.map(|v| if v <= 0.04045 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) })
}

impl Params {
    /// A plain surface in an sRGB colour (Godot's albedo_color).
    pub fn plain(color: [f32; 3], roughness: f32, metallic: f32) -> Params {
        let c = linear(color);
        Params {
            base: [c[0], c[1], c[2], Mode::Plain as u32 as f32],
            third: [0.0, 0.0, 0.0, roughness],
            extra: [0.5, 0.0, metallic, 0.0],
            ..Default::default()
        }
    }

    pub fn mode(mut self, mode: Mode) -> Self {
        self.base[3] = mode as u32 as f32;
        self
    }
}

pub struct Layouts {
    pub material: wgpu::BindGroupLayout,
    pub joints: wgpu::BindGroupLayout,
}

impl Layouts {
    pub fn new(device: &wgpu::Device) -> Self {
        let stages = wgpu::ShaderStages::VERTEX_FRAGMENT;
        let uniform = |binding| wgpu::BindGroupLayoutEntry {
            binding,
            visibility: stages,
            ty: wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, has_dynamic_offset: false, min_binding_size: None },
            count: None,
        };
        let texture = |binding| wgpu::BindGroupLayoutEntry {
            binding,
            visibility: stages,
            ty: wgpu::BindingType::Texture {
                sample_type: wgpu::TextureSampleType::Float { filterable: true },
                view_dimension: wgpu::TextureViewDimension::D2,
                multisampled: false,
            },
            count: None,
        };
        let material = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("dressing material"),
            entries: &[
                uniform(0),
                texture(1),
                texture(2),
                wgpu::BindGroupLayoutEntry {
                    binding: 3,
                    visibility: stages,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
            ],
        });
        let joints = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("dressing joints"),
            entries: &[uniform(0)],
        });
        Self { material, joints }
    }
}

/// A texture with its mip chain, sRGB for colour or linear for data.
pub fn texture(device: &wgpu::Device, queue: &wgpu::Queue, image: assets::Image, srgb: bool) -> wgpu::TextureView {
    let mips = image.mips();
    let format = if srgb { wgpu::TextureFormat::Rgba8UnormSrgb } else { wgpu::TextureFormat::Rgba8Unorm };
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("dressing"),
        size: wgpu::Extent3d { width: mips[0].width, height: mips[0].height, depth_or_array_layers: 1 },
        mip_level_count: mips.len() as u32,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    for (level, m) in mips.iter().enumerate() {
        queue.write_texture(
            wgpu::TexelCopyTextureInfo { texture: &texture, mip_level: level as u32, origin: wgpu::Origin3d::ZERO, aspect: wgpu::TextureAspect::All },
            &m.pixels,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(m.width * 4), rows_per_image: None },
            wgpu::Extent3d { width: m.width, height: m.height, depth_or_array_layers: 1 },
        );
    }
    texture.create_view(&Default::default())
}

pub fn sampler(device: &wgpu::Device) -> wgpu::Sampler {
    device.create_sampler(&wgpu::SamplerDescriptor {
        label: Some("dressing"),
        address_mode_u: wgpu::AddressMode::Repeat,
        address_mode_v: wgpu::AddressMode::Repeat,
        mag_filter: wgpu::FilterMode::Linear,
        min_filter: wgpu::FilterMode::Linear,
        mipmap_filter: wgpu::MipmapFilterMode::Linear,
        anisotropy_clamp: 4,
        ..Default::default()
    })
}

/// A material's bind group and its uniform, kept so per-frame values (a ponytail's swing) can change.
pub struct MaterialGpu {
    pub bind_group: wgpu::BindGroup,
    pub params: Params,
}

pub fn material(
    device: &wgpu::Device,
    layouts: &Layouts,
    sampler: &wgpu::Sampler,
    params: Params,
    tex0: &wgpu::TextureView,
    tex1: &wgpu::TextureView,
) -> MaterialGpu {
    let buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("dressing material"),
        contents: bytemuck::bytes_of(&params),
        usage: wgpu::BufferUsages::UNIFORM,
    });
    let bind_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("dressing material"),
        layout: &layouts.material,
        entries: &[
            wgpu::BindGroupEntry { binding: 0, resource: buffer.as_entire_binding() },
            wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(tex0) },
            wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(tex1) },
            wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::Sampler(sampler) },
        ],
    });
    MaterialGpu { bind_group, params }
}
