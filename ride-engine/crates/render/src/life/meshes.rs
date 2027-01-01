//! The life's models as GPU meshes: the generated people and animals from their glb files (every uv set kept, as
//! their shaders read them), and life_meshes.gd's flag on its pole and string of bunting.

use glam::Vec3;
use wgpu::util::DeviceExt;

#[repr(C)]
#[derive(Clone, Copy, Default, bytemuck::Pod, bytemuck::Zeroable)]
pub struct LifeVertex {
    pub position: [f32; 3],
    pub normal: [f32; 3],
    pub uv: [f32; 2],
    pub color: [u8; 4],
    pub uv1: [f32; 2],
    pub uv2: [f32; 2],
    pub uv3: [f32; 2],
}

impl LifeVertex {
    pub const ATTRIBUTES: [wgpu::VertexAttribute; 7] = [
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x3, offset: 0, shader_location: 0 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x3, offset: 12, shader_location: 1 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x2, offset: 24, shader_location: 2 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Unorm8x4, offset: 32, shader_location: 3 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x2, offset: 36, shader_location: 9 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x2, offset: 44, shader_location: 10 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x2, offset: 52, shader_location: 11 },
    ];
}

/// Where an instance stands, its shader's custom data (Godot's INSTANCE_CUSTOM) and which shader path it takes.
#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
pub struct LifeInstance {
    pub model: [[f32; 4]; 4],
    pub custom: [f32; 4],
    pub extra: [f32; 4],
}

impl LifeInstance {
    pub const ATTRIBUTES: [wgpu::VertexAttribute; 6] = [
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x4, offset: 0, shader_location: 4 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x4, offset: 16, shader_location: 5 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x4, offset: 32, shader_location: 6 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x4, offset: 48, shader_location: 7 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x4, offset: 64, shader_location: 8 },
        wgpu::VertexAttribute { format: wgpu::VertexFormat::Float32x4, offset: 80, shader_location: 12 },
    ];
}

/// life.wgsl's paths, in each instance's `extra.x`.
pub const COW: f32 = 0.0;
pub const PEOPLE: f32 = 10.0;
pub const FLAG: f32 = 20.0;
pub const BUNTING: f32 = 22.0;

pub struct LifeMesh {
    pub vertices: wgpu::Buffer,
    pub indices: wgpu::Buffer,
    pub count: u32,
    /// Model-space bounds, for culling.
    pub min: Vec3,
    pub max: Vec3,
    /// Coarser index lists over the same vertices (`lod`), for a crowd's people and the grazing animals further off.
    pub lods: Vec<crate::lod::Lod>,
}

impl LifeMesh {
    pub fn new(device: &wgpu::Device, vertices: &[LifeVertex], indices: &[u32]) -> Option<LifeMesh> {
        if indices.is_empty() {
            return None;
        }
        let (min, max) = vertices.iter().fold((Vec3::MAX, Vec3::MIN), |(lo, hi), v| (lo.min(v.position.into()), hi.max(v.position.into())));
        let buffer = |contents: &[u8], usage| device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("life"), contents, usage });
        Some(LifeMesh {
            vertices: buffer(bytemuck::cast_slice(vertices), wgpu::BufferUsages::VERTEX),
            indices: buffer(bytemuck::cast_slice(indices), wgpu::BufferUsages::INDEX),
            count: indices.len() as u32,
            min,
            max,
            lods: Vec::new(),
        })
    }

    /// The index list to draw from `distance` metres away, or into a shadow map of `texel` metre texels.
    pub fn level(&self, distance: f32, texel: f32) -> (&wgpu::Buffer, u32) {
        crate::lod::pick(&self.lods, (&self.indices, self.count), distance, texel)
    }

    /// A glb's meshes merged into one, as Godot's Look.meshes keeps the file's first (and only) mesh.
    pub fn load(device: &wgpu::Device, library: &assets::Library, path: &str) -> Option<LifeMesh> {
        let model = library.model(path)?;
        let mut vertices = Vec::new();
        let mut indices = Vec::new();
        for p in model.merged() {
            let base = vertices.len() as u32;
            let at = |list: &[[f32; 2]], k: usize| list.get(k).copied().unwrap_or_default();
            vertices.extend((0..p.positions.len()).map(|k| LifeVertex {
                position: p.positions[k],
                normal: p.normals.get(k).copied().unwrap_or([0.0, 1.0, 0.0]),
                uv: at(&p.uvs, k),
                color: p.colors.get(k).copied().unwrap_or([255; 4]),
                uv1: at(&p.uvs1, k),
                uv2: at(&p.uvs2, k),
                uv3: at(&p.uvs3, k),
            }));
            indices.extend(p.indices.iter().map(|i| i + base));
        }
        let mut mesh = LifeMesh::new(device, &vertices, &indices)?;
        // The people's and animals' moves read only their vertices, which every level keeps.
        let positions: Vec<[f32; 3]> = vertices.iter().map(|v| v.position).collect();
        mesh.lods = crate::lod::upload(device, &crate::lod::simplify(&positions, &indices));
        Some(mesh)
    }
}

/// A pole `height` tall with a `size` flag at its top flying along +x, the cloth's uv out from the pole and down; the
/// pole's corners carry uv.x -1 and its paint (sRGB) in their colour.
pub fn flag(height: f32, size: [f32; 2], pole: [u8; 3]) -> (Vec<LifeVertex>, Vec<u32>) {
    let (cols, rows) = (12u32, 5u32);
    let mut v = Vec::new();
    let mut idx = Vec::new();
    for j in 0..=rows {
        for i in 0..=cols {
            let (u, w) = (i as f32 / cols as f32, j as f32 / rows as f32);
            v.push(LifeVertex {
                position: [u * size[0], height - w * size[1], 0.0],
                normal: [0.0, 0.0, 1.0],
                uv: [u, w],
                color: [255; 4],
                ..Default::default()
            });
        }
    }
    for j in 0..rows {
        for i in 0..cols {
            let a = j * (cols + 1) + i;
            idx.extend([a, a + 1, a + cols + 1, a + 1, a + cols + 2, a + cols + 1]);
        }
    }
    let top = if height < 3.0 { 0.02 } else { 0.035 };
    let base = v.len() as u32;
    let segments = 6;
    for k in 0..=segments {
        let a = k as f32 / segments as f32 * std::f32::consts::TAU;
        let (s, c) = a.sin_cos();
        for (y, r) in [(-0.05, top * 1.2), (height + 0.05, top)] {
            v.push(LifeVertex {
                position: [c * r, y, s * r],
                normal: [c, 0.0, s],
                uv: [-1.0, 0.0],
                color: [pole[0], pole[1], pole[2], 255],
                ..Default::default()
            });
        }
    }
    for k in 0..segments {
        let a = base + k * 2;
        idx.extend([a, a + 1, a + 2, a + 1, a + 3, a + 2]);
    }
    (v, idx)
}

/// Pennants on a line across z from -1 to 1 (stretched to the street), sagging from 5.4 m to 4.6 m in the middle;
/// colours by the scheme, uv.y how far down a pennant.
pub fn bunting(scheme: usize) -> (Vec<LifeVertex>, Vec<u32>) {
    const COLOURS: [[f32; 3]; 5] = [[0.8, 0.08, 0.06], [0.95, 0.95, 0.92], [0.08, 0.3, 0.7], [0.95, 0.75, 0.1], [0.1, 0.55, 0.2]];
    let count = 22;
    let mut v = Vec::new();
    for k in 0..count {
        let z = (k as f32 + 0.5) / count as f32 * 2.0 - 1.0;
        let sag = 5.4 - 0.8 * (1.0 - z * z);
        let c = COLOURS[(k + scheme * 2) % COLOURS.len()].map(|x| (x * 255.0).round() as u8);
        let color = [c[0], c[1], c[2], 255];
        for (position, uv) in [([0.0, sag, z - 0.03], [0.0, 0.0]), ([0.0, sag, z + 0.03], [0.0, 0.0]), ([0.0, sag - 0.3, z], [0.0, 1.0])] {
            v.push(LifeVertex { position, normal: [1.0, 0.0, 0.0], uv, color, ..Default::default() });
        }
    }
    let idx = (0..v.len() as u32).collect();
    (v, idx)
}
