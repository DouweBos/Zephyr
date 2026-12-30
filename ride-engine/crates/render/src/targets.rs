//! The frame's textures: the scene at the render size (HDR colour, motion, depth), the temporal history at the
//! output size, and the bloom chain.

pub const HDR: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;
pub const MOTION: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;
pub const DEPTH: wgpu::TextureFormat = wgpu::TextureFormat::Depth32Float;
pub const BLOOM_LEVELS: usize = 5;

pub struct Target {
    #[allow(dead_code)]
    pub texture: wgpu::Texture,
    pub view: wgpu::TextureView,
}

pub fn target(device: &wgpu::Device, label: &str, size: (u32, u32), format: wgpu::TextureFormat) -> Target {
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some(label),
        size: wgpu::Extent3d { width: size.0.max(1), height: size.1.max(1), depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let view = texture.create_view(&Default::default());
    Target { texture, view }
}

pub struct Targets {
    pub render: (u32, u32),
    pub output: (u32, u32),
    pub color: Target,
    /// The wet road's reflections at half the render size, added by the resolve.
    pub reflection: Target,
    pub motion: Target,
    pub depth: Target,
    /// Ping-ponged each frame: one is read, the other written.
    pub history: [Target; 2],
    pub bloom: Vec<Target>,
    /// Ambient occlusion at half the render size; `fresh` until it's first cleared.
    pub ao: Target,
    pub ao_size: (u32, u32),
    pub fresh: bool,
}

impl Targets {
    pub fn new(device: &wgpu::Device, render: (u32, u32), output: (u32, u32)) -> Self {
        let mut bloom = Vec::new();
        let mut size = output;
        for i in 0..BLOOM_LEVELS {
            size = ((size.0 / 2).max(1), (size.1 / 2).max(1));
            bloom.push(target(device, &format!("bloom {i}"), size, HDR));
        }
        let ao_size = ((render.0 / 2).max(1), (render.1 / 2).max(1));
        Self {
            render,
            output,
            color: target(device, "scene", render, HDR),
            reflection: target(device, "reflection", ao_size, HDR),
            motion: target(device, "motion", render, MOTION),
            depth: target(device, "depth", render, DEPTH),
            history: [target(device, "history a", output, HDR), target(device, "history b", output, HDR)],
            bloom,
            ao: target(device, "ao", ao_size, crate::ao::FORMAT),
            ao_size,
            fresh: true,
        }
    }
}
