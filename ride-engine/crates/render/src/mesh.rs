//! Packs WorldLink meshes into vertex buffers, with each part's paint baked into its vertices.

use bytemuck::{Pod, Zeroable};
use wgpu::util::DeviceExt;

/// What the fragment shader does with a surface, in the vertex colour's alpha.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
#[repr(u8)]
pub enum Material {
    Plain = 0,
    Terrain = 1,
    Water = 2,
    Road = 3,
    Foliage = 4,
    Glass = 5,
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
pub struct Vertex {
    pub position: [f32; 3],
    pub normal: [f32; 3],
    /// sRGB paint and the material in alpha.
    pub color: [u8; 4],
}

impl Vertex {
    pub const ATTRIBUTES: [wgpu::VertexAttribute; 3] =
        wgpu::vertex_attr_array![0 => Float32x3, 1 => Float32x3, 2 => Unorm8x4];

    pub fn layout() -> wgpu::VertexBufferLayout<'static> {
        wgpu::VertexBufferLayout {
            array_stride: size_of::<Vertex>() as u64,
            step_mode: wgpu::VertexStepMode::Vertex,
            attributes: &Self::ATTRIBUTES,
        }
    }
}

/// One instance: its model matrix, column by column.
#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
pub struct Instance {
    pub model: [[f32; 4]; 4],
}

impl Instance {
    pub const IDENTITY: Instance =
        Instance { model: [[1., 0., 0., 0.], [0., 1., 0., 0.], [0., 0., 1., 0.], [0., 0., 0., 1.]] };
    pub const ATTRIBUTES: [wgpu::VertexAttribute; 4] =
        wgpu::vertex_attr_array![3 => Float32x4, 4 => Float32x4, 5 => Float32x4, 6 => Float32x4];

    pub fn layout() -> wgpu::VertexBufferLayout<'static> {
        wgpu::VertexBufferLayout {
            array_stride: size_of::<Instance>() as u64,
            step_mode: wgpu::VertexStepMode::Instance,
            attributes: &Self::ATTRIBUTES,
        }
    }
}

/// A mesh on the GPU.
pub struct GpuMesh {
    pub vertices: wgpu::Buffer,
    pub indices: wgpu::Buffer,
    pub count: u32,
    /// Bounds in its own space, for culling.
    pub min: [f32; 3],
    pub max: [f32; 3],
}

impl GpuMesh {
    pub fn new(device: &wgpu::Device, mesh: &zwl::Mesh, color: [u8; 3], material: Material) -> Option<Self> {
        if mesh.is_empty() {
            return None;
        }
        let paint = [color[0], color[1], color[2], material as u8];
        let vertices: Vec<Vertex> = mesh
            .positions
            .iter()
            .zip(&mesh.normals)
            .map(|(&position, &normal)| Vertex { position, normal, color: paint })
            .collect();
        let (mut min, mut max) = ([f32::MAX; 3], [f32::MIN; 3]);
        for p in &mesh.positions {
            for i in 0..3 {
                min[i] = min[i].min(p[i]);
                max[i] = max[i].max(p[i]);
            }
        }
        Some(Self {
            vertices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: None,
                contents: bytemuck::cast_slice(&vertices),
                usage: wgpu::BufferUsages::VERTEX,
            }),
            indices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: None,
                contents: bytemuck::cast_slice(&mesh.indices),
                usage: wgpu::BufferUsages::INDEX,
            }),
            count: mesh.indices.len() as u32,
            min,
            max,
        })
    }
}

/// A scenery part's paint and material, by the part's name. A first pass at the stylized palette; the look work
/// replaces it with Zephyr World's own materials.
pub fn part_paint(kind: u8, name: &str) -> ([u8; 3], Material) {
    match name {
        "leaves" | "foliage" => ([112, 150, 68], Material::Foliage),
        "needles" | "conifer" => ([70, 104, 62], Material::Foliage),
        "trunk" => ([98, 76, 58], Material::Plain),
        "rock" => ([150, 146, 136], Material::Plain),
        "roof" => ([176, 86, 62], Material::Plain),
        "wall" => ([236, 228, 212], Material::Plain),
        "glass" => ([60, 74, 86], Material::Glass),
        "iron" => ([58, 60, 62], Material::Plain),
        "sprintPaint" => ([46, 160, 80], Material::Plain),
        "climbPaint" => ([210, 60, 50], Material::Plain),
        _ => (kind_paint(kind), Material::Plain),
    }
}

/// Paint for a part named only "paint", by its scenery kind (SceneryKind's raw values).
fn kind_paint(kind: u8) -> [u8; 3] {
    match kind {
        8 => [60, 62, 64],               // lamp post
        9 => [168, 160, 146],            // stone wall
        10 | 32 => [200, 200, 196],      // railing, parapet
        14..=17 => [176, 172, 164],      // pier, deck, pylon, cable
        26 | 40 | 43 => [240, 236, 226], // boat, sailboat, sails
        33 => [220, 60, 40],             // snow pole
        34 => [110, 150, 60],            // vine block
        35 => [150, 150, 84],            // tussock
        38 => [90, 70, 56],              // cow
        39 => [232, 228, 216],           // sheep
        44 => [120, 84, 60],             // horse
        41 | 42 => [200, 60, 50],        // flag, bunting
        _ => [214, 206, 192],
    }
}
