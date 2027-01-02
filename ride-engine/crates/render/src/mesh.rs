//! Packs WorldLink meshes into vertex buffers, with each part's paint baked into its vertices.

use bytemuck::{Pod, Zeroable};
use wgpu::util::DeviceExt;

/// Which surface shader draws a mesh: each is a fragment entry point in the material shaders.
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug, PartialOrd, Ord)]
pub enum Material {
    Plain,
    Terrain,
    Water,
    Road,
    Foliage,
    Glass,
    Rider,
    /// Limewashed walls (plaster.gdshader): alpha 0 marks trim, 128 a house's own wash by where it stands.
    Plaster,
    /// Fired clay roofs and brick (clay.gdshader): alpha picks the island's tiles.
    Clay,
    /// Laid stone (stone.gdshader): alpha picks the stone and its bond (paint.wgsl's STONE_*).
    Stone,
    Bark,
    SnowWall,
    Ice,
    /// A portal gate's veil and glowing channels (veil.wgsl): alpha picks where the gate leads, 255 the channels.
    Veil,
    /// A road tunnel's lining, portals and rock (tunnel.wgsl): alpha / 16 picks the surface.
    Tunnel,
}

impl Material {
    pub const ALL: [Material; 15] = [
        Material::Plain,
        Material::Terrain,
        Material::Water,
        Material::Road,
        Material::Foliage,
        Material::Glass,
        Material::Rider,
        Material::Plaster,
        Material::Clay,
        Material::Stone,
        Material::Bark,
        Material::SnowWall,
        Material::Ice,
        Material::Veil,
        Material::Tunnel,
    ];

    pub fn entry_point(self) -> &'static str {
        match self {
            Material::Plain => "fs_plain",
            Material::Terrain => "fs_terrain",
            Material::Water => "fs_water",
            Material::Road => "fs_road",
            Material::Foliage => "fs_foliage",
            Material::Glass => "fs_glass",
            Material::Rider => "fs_rider",
            Material::Plaster => "fs_plaster",
            Material::Clay => "fs_clay",
            Material::Stone => "fs_stone",
            Material::Bark => "fs_bark",
            Material::SnowWall => "fs_snow_wall",
            Material::Ice => "fs_ice",
            Material::Veil => "fs_veil",
            Material::Tunnel => "fs_tunnel",
        }
    }

    /// Its vertex entry point: the terrain unpacks its cover so each share interpolates on its own.
    pub fn vertex_entry(self) -> &'static str {
        if self == Material::Terrain { "vs_terrain" } else { "vs_main" }
    }

    /// Whether it's a building, wall or plant that can stand between the high camera and the rider.
    pub fn occludes(self) -> bool {
        matches!(self, Material::Plain | Material::Foliage | Material::Glass | Material::Plaster | Material::Clay | Material::Stone | Material::Bark | Material::SnowWall)
    }

    /// Whether it casts the sun's shadow.
    pub fn casts(self) -> bool {
        !matches!(self, Material::Water | Material::Veil)
    }
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
pub struct Vertex {
    pub position: [f32; 3],
    pub normal: [f32; 3],
    /// Zephyr's packed uvs: the terrain's and road's shaders read them as data.
    pub uv: [f32; 2],
    /// sRGB paint, and a per-material value in alpha.
    pub color: [u8; 4],
}

impl Vertex {
    pub const ATTRIBUTES: [wgpu::VertexAttribute; 4] =
        wgpu::vertex_attr_array![0 => Float32x3, 1 => Float32x3, 2 => Float32x2, 3 => Unorm8x4];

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
        wgpu::vertex_attr_array![4 => Float32x4, 5 => Float32x4, 6 => Float32x4, 7 => Float32x4];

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
    pub material: Material,
    /// Bounds in its own space, for culling.
    pub min: [f32; 3],
    pub max: [f32; 3],
    /// Coarser index lists over the same vertices, nearest first.
    pub lods: Vec<crate::lod::Lod>,
}

impl GpuMesh {
    /// The index list to draw from `distance` metres away (`lod::pick`; `texel` 0 outside shadow maps).
    pub fn level(&self, distance: f32, texel: f32) -> (&wgpu::Buffer, u32) {
        crate::lod::pick(&self.lods, (&self.indices, self.count), distance, texel)
    }

    pub fn new(device: &wgpu::Device, mesh: &zwl::Mesh, color: [u8; 3], material: Material) -> Option<Self> {
        Self::painted(device, mesh, |_| [color[0], color[1], color[2], 255], material)
    }

    /// With each vertex's paint (sRGB, and the material's value in alpha) by its index.
    pub fn painted(device: &wgpu::Device, mesh: &zwl::Mesh, paint: impl Fn(usize) -> [u8; 4], material: Material) -> Option<Self> {
        if mesh.is_empty() {
            return None;
        }
        let uvs = mesh.uvs.iter().copied().chain(std::iter::repeat([0.0, 0.0]));
        let vertices: Vec<Vertex> = mesh
            .positions
            .iter()
            .zip(&mesh.normals)
            .zip(uvs)
            .enumerate()
            .map(|(i, ((&position, &normal), uv))| Vertex { position, normal, uv, color: paint(i) })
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
                usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_SRC,
            }),
            indices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: None,
                contents: bytemuck::cast_slice(&mesh.indices),
                usage: wgpu::BufferUsages::INDEX | wgpu::BufferUsages::COPY_SRC,
            }),
            count: mesh.indices.len() as u32,
            material,
            min,
            max,
            lods: Vec::new(),
        })
    }
}


/// SceneryKind's raw values that pick their own materials (climbs.gd, look.gd).
pub(crate) mod kind {
    pub const HOUSE: u8 = 5;
    pub const LIGHTHOUSE: u8 = 7;
    pub const LAMP_POST: u8 = 8;
    pub const FAR_HOUSE: u8 = 27;
    pub const QUAY: u8 = 31;
    pub const PARAPET: u8 = 32;
    pub const FAN: u8 = 37;
    pub const HORSE: u8 = 44;
    pub const CLIMB_HOUSE: u8 = 46;
    pub const FAR_CLIMB_HOUSE: u8 = 47;
    pub const CLIMB_FEATURE: u8 = 48;
    pub const SNOW_BANK: u8 = 49;
    pub const SERAC: u8 = 50;
    pub const TUSSOCK: u8 = 35;
    pub const PORTAL: u8 = 59;
    pub const PORTAL_VEIL: u8 = 60;
    pub const LOCK_WALL: u8 = 61;
    pub const LOCK_GATE: u8 = 62;
    pub const TUNNEL_PORTAL: u8 = 69;
    pub const TUNNEL_LINING: u8 = 70;
}

/// Each portal gate's light by where it leads (`place::portals::CLIMBS`, then Gate Plaza): the Ventoux's limestone
/// gold, the Alpe's meadow green, the Stelvio's ice blue, the Koppenberg's amber and the sea's turquoise.
const PORTAL_GLOW: [[u8; 3]; 5] = [[255, 222, 160], [150, 240, 190], [170, 212, 255], [240, 200, 120], [110, 226, 236]];

/// Stone's bonds and tints, as paint.wgsl reads them from alpha (a multiple of 32).
const STONE_PLAIN: u8 = 0;
const STONE_RUBBLE: u8 = 32; // + 0 Ventoux, 32 Alps, 64 Flanders
const STONE_ASHLAR: u8 = 128;
const STONE_BOARDS: u8 = 160; // + 0 Alps, 32 elsewhere
// Tunnel surfaces (tunnel.wgsl), alpha / 16: the lining's panels, shotcrete, concrete, the lining's courses, blasted
// rock, a bare vault's cut rock, a headwall's ashlar, its voussoirs and the lit SOS sign.
const TUNNEL_PANEL: u8 = 0;
const TUNNEL_SHOTCRETE: u8 = 16;
const TUNNEL_CONCRETE: u8 = 32;
const TUNNEL_COURSES: u8 = 48;
const TUNNEL_ROCK: u8 = 64;
const TUNNEL_CUT_ROCK: u8 = 80;
const TUNNEL_ASHLAR: u8 = 96;
const TUNNEL_VOUSSOIR: u8 = 112;
const TUNNEL_SIGN: u8 = 128;

/// A scenery part's paint (sRGB, and the material's value in alpha) and material, by its model and name: Zephyr
/// World's Climbs.material and Look.part_material.
pub fn part_paint(k: u8, variant: u8, name: &str) -> ([u8; 4], Material) {
    let climb = matches!(k, kind::CLIMB_HOUSE | kind::FAR_CLIMB_HOUSE | kind::CLIMB_FEATURE);
    // 0 the Ventoux, 1 the Alps, 2 Flanders (Climbs._island).
    let island = if k == kind::CLIMB_FEATURE {
        if variant == 1 { 0 } else { 1 }
    } else if variant <= 2 {
        0
    } else if variant <= 5 {
        1
    } else {
        2
    };
    let white = |a: u8| [255, 255, 255, a];
    match (name, k) {
        ("rock", _) if climb => return (white(STONE_RUBBLE + 32 * island), Material::Stone),
        ("trunk", _) if climb => return (white(STONE_BOARDS + if island == 1 { 0 } else { 32 }), Material::Stone),
        ("roof", _) if climb => return (white(64 * (island + 1)), Material::Clay),
        ("paint", kind::SNOW_BANK) => return ([255; 4], Material::SnowWall),
        ("paint", kind::SERAC) => return ([255; 4], Material::Ice),
        ("rock", kind::PORTAL) => return (white(STONE_ASHLAR), Material::Stone),
        ("slate", kind::PORTAL) => return ([36, 40, 46, 255], Material::Plain),
        ("gilt", kind::PORTAL) => return ([222, 184, 108, 255], Material::Plain),
        ("glow", kind::PORTAL) | ("veil", kind::PORTAL_VEIL) => {
            let [r, g, b] = PORTAL_GLOW[(variant as usize).min(PORTAL_GLOW.len() - 1)];
            return ([r, g, b, if k == kind::PORTAL { 255 } else { 40 * variant.min(4) }], Material::Veil);
        }
        ("rock", kind::QUAY) => return (white(STONE_ASHLAR), Material::Stone),
        // A lock's bluestone coping and concrete, and its gates' white-painted beams and rails.
        ("rock", kind::LOCK_WALL) => return ([150, 156, 160, STONE_ASHLAR], Material::Stone),
        ("paint", kind::LOCK_WALL | kind::LOCK_GATE) => return ([236, 236, 230, 255], Material::Plain),
        // A tunnel's surfaces, each painted by tunnel.wgsl's TUNNEL_* code.
        ("rock", kind::TUNNEL_PORTAL | kind::TUNNEL_LINING) => return (white(TUNNEL_ROCK), Material::Tunnel),
        ("cutRock", _) => return (white(TUNNEL_CUT_ROCK), Material::Tunnel),
        ("tunnelPanel", _) => return (white(TUNNEL_PANEL), Material::Tunnel),
        ("shotcrete", _) => return (white(TUNNEL_SHOTCRETE), Material::Tunnel),
        ("kerb", _) => return (white(TUNNEL_CONCRETE), Material::Tunnel),
        ("liningStone", _) => return (white(TUNNEL_COURSES), Material::Tunnel),
        ("ashlar", kind::TUNNEL_PORTAL) => return (white(TUNNEL_ASHLAR), Material::Tunnel),
        ("voussoir", _) => return (white(TUNNEL_VOUSSOIR), Material::Tunnel),
        ("sosSign", _) => return (white(TUNNEL_SIGN), Material::Tunnel),
        ("sosCabinet", _) => return ([196, 74, 22, 255], Material::Plain),
        ("ashlar", _) => return (white(STONE_ASHLAR), Material::Stone),
        ("rock", kind::LIGHTHOUSE) => return ([230, 225, 210, 255], Material::Glass),
        ("roof", kind::LIGHTHOUSE) => return ([204, 43, 33, 255], Material::Plaster),
        ("rock", kind::PARAPET) | ("wall", kind::PARAPET) if name == "rock" || variant == 0 => {
            let tint = match variant {
                4 => 0,
                3 => 1,
                _ => 2,
            };
            return (white(STONE_RUBBLE + 32 * tint), Material::Stone);
        }
        _ => {}
    }
    let lamp = k == kind::LAMP_POST;
    match name {
        // A lamp's globe glows; alpha 255 tells the glass it's a lamp.
        "glass" => ([13, 15, 18, if lamp { 255 } else { 0 }], Material::Glass),
        "wall" if lamp => ([230, 225, 210, 255], Material::Glass),
        "wall" => {
            let washed = matches!(k, kind::HOUSE | kind::FAR_HOUSE | kind::CLIMB_HOUSE | kind::FAR_CLIMB_HOUSE);
            ([255, 255, 255, if washed { 128 } else { 255 }], Material::Plaster)
        }
        "trunk" => ([87, 69, 56, 255], Material::Bark),
        "rock" => (white(STONE_PLAIN), Material::Stone),
        "roof" => ([255, 255, 255, 0], Material::Clay),
        "paint" if (kind::FAN..=kind::HORSE).contains(&k) => (opaque(life_paint(k)), Material::Plain),
        // Segment signs and road markings: Theme.World's sign white, sprint green and climb red.
        "paint" => ([242, 240, 230, 255], Material::Plain),
        "sprintPaint" => ([46, 158, 79, 255], Material::Plain),
        "climbPaint" => ([207, 46, 41, 255], Material::Plain),
        // Painted ironwork, not a black mirror.
        "iron" => ([51, 56, 56, 255], Material::Plain),
        // Zephyr World swaps the app's trees for its own models; until those draw here, their leaves stay leafy.
        "leaves" => ([168, 204, 102, 255], Material::Foliage),
        // Dune and marsh grass: a grey, straw-tipped green that sits on the sand rather than a black spike.
        "marram" => ([150, 160, 96, 255], Material::Plain),
        // Reeds lit like grass; alpha 0 asks the foliage shader to turn each clump somewhere between green and straw.
        "foliage" if k == kind::TUSSOCK => ([122, 148, 74, 0], Material::Foliage),
        "tyre" => ([22, 22, 24, 255], Material::Plain),
        "carSilver" => ([140, 145, 152, 255], Material::Plain),
        // Galvanised guard rails: a pale steel grey that reads against the asphalt and the grass.
        "steel" => ([150, 156, 162, 255], Material::Plain),
        "needles" | "conifer" if k <= 3 => ([90, 128, 80, 255], Material::Foliage),
        _ => ([26, 43, 15, 255], Material::Foliage),
    }
}

fn opaque(c: [u8; 3]) -> [u8; 4] {
    [c[0], c[1], c[2], 255]
}

/// Paint for the animals, boats and flags Zephyr World draws with its own models (Life).
fn life_paint(k: u8) -> [u8; 3] {
    match k {
        38 => [90, 70, 56],              // cow
        39 => [232, 228, 216],           // sheep
        44 => [120, 84, 60],             // horse
        41 | 42 => [200, 60, 50],        // flag, bunting
        _ => [240, 236, 226],            // fan, boats, sails
    }
}

/// Stylized.mark_trim: a wall's pieces no thicker than 20 cm in two directions (window frames, glazing bars) are trim,
/// which the plaster paints white whatever the house's wash.
pub fn trim(mesh: &zwl::Mesh) -> Vec<bool> {
    const TRIM: f32 = 0.2;
    let n = mesh.positions.len();
    let mut parent: Vec<usize> = (0..n).collect();
    fn root(parent: &mut [usize], mut i: usize) -> usize {
        while parent[i] != i {
            parent[i] = parent[parent[i]];
            i = parent[i];
        }
        i
    }
    for t in mesh.indices.chunks_exact(3) {
        let a = root(&mut parent, t[0] as usize);
        for &j in &t[1..] {
            let b = root(&mut parent, j as usize);
            if a != b {
                parent[b] = a;
            }
        }
    }
    let mut boxes = vec![([f32::MAX; 3], [f32::MIN; 3]); n];
    for i in 0..n {
        let r = root(&mut parent, i);
        for c in 0..3 {
            boxes[r].0[c] = boxes[r].0[c].min(mesh.positions[i][c]);
            boxes[r].1[c] = boxes[r].1[c].max(mesh.positions[i][c]);
        }
    }
    (0..n)
        .map(|i| {
            let (lo, hi) = boxes[root(&mut parent, i)];
            let mut size = [hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]];
            size.sort_by(f32::total_cmp);
            size[1] < TRIM
        })
        .collect()
}
