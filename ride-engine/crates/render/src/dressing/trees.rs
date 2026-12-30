//! Zephyr World's generated trees in place of the app's (world_view.gd's `_own_models`, look.gd's `tree` and
//! `lod_instances`): each species' full model out to LOD_NEAR and its lighter mid model beyond, crossing over per tree
//! in dithered bands, placed in small cells so few trees past their crossover still run their vertices.

use std::collections::HashMap;

use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

use super::material::{self, MaterialGpu, Params, CROWN, SHRUB};
use super::Mesh;
use crate::mesh::Instance;

pub const LOD_NEAR: f32 = 24.0;
pub const LOD_MARGIN: f32 = 12.0;
/// Past this each tree crosses over to its impostor (impostor.rs).
pub const LOD_DISTANCE: f32 = 60.0;
/// Cells wholly past this from the eye cast their trees' impostors rather than their mid models.
pub const SHADOW_IMPOSTOR_FROM: f32 = LOD_DISTANCE;
const NEAR_CELL: f32 = 24.0;

/// SceneryKind raw values Zephyr World draws with its own trees.
pub const KINDS: [u8; 4] = [0, 1, 2, 3];
const SHRUB_KIND: u8 = 1;
const POPLAR: u8 = 3;

/// How tall the world places each species' variants, foot to crown (the app's tree models' heights).
pub fn placed_height(kind: u8, variant: u8) -> f32 {
    let heights: &[f32] = match kind {
        0 => &[10.55, 11.02, 11.22],
        1 => &[2.45, 2.72, 2.77],
        2 => &[14.4, 17.4],
        _ => &[17.12],
    };
    heights[variant as usize % heights.len()]
}

struct Spec {
    kind: u8,
    file: &'static str,
    variants: usize,
    /// Stylized.SURFACES' mean colour of the species' bark photo.
    bark: [f32; 3],
    tint: [f32; 3],
    foliage: &'static str,
}

const SPECIES: [Spec; 4] = [
    Spec { kind: 0, file: "broadleaf", variants: 3, bark: [0.4, 0.35, 0.3], tint: [0.62, 0.8, 0.42], foliage: "broadleaf" },
    Spec { kind: POPLAR, file: "poplar", variants: 2, bark: [0.45, 0.41, 0.35], tint: [0.6, 0.78, 0.4], foliage: "broadleaf" },
    Spec { kind: SHRUB_KIND, file: "shrub", variants: 2, bark: [0.4, 0.35, 0.3], tint: [0.55, 0.72, 0.36], foliage: "broadleaf" },
    Spec { kind: 2, file: "conifer", variants: 2, bark: [0.34, 0.27, 0.22], tint: [0.5, 0.66, 0.42], foliage: "conifer" },
];

/// One surface of a tree level: its mesh, the material drawing it at that level's distances, and whether it's bark.
pub struct Part {
    pub mesh: Mesh,
    pub material: MaterialGpu,
    pub bark: bool,
}

pub struct Tree {
    pub near: Vec<Part>,
    /// Empty when the species has no mid model: the full one then carries on.
    pub mid: Vec<Part>,
    /// The full model's height, which `placed_height` scales it to.
    pub height: f32,
    /// The full model's bounds, which its impostor's cards span.
    pub bounds: (Vec3, Vec3),
}

/// One kind and variant's trees in a tile, sorted by cell.
pub struct TreeGroup {
    pub kind: u8,
    pub variant: usize,
    pub instances: wgpu::Buffer,
    pub cells: Vec<Cell>,
    pub min: Vec3,
    pub max: Vec3,
}

pub struct Cell {
    pub first: u32,
    pub count: u32,
    pub centre: Vec3,
    pub reach: f32,
    pub min: Vec3,
    pub max: Vec3,
}

pub fn load(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    library: &assets::Library,
    layouts: &material::Layouts,
    sampler: &wgpu::Sampler,
    white: &wgpu::TextureView,
) -> HashMap<u8, Vec<Tree>> {
    let mut leaves: HashMap<&str, Option<wgpu::TextureView>> = HashMap::new();
    let mut out = HashMap::new();
    for spec in &SPECIES {
        let picture = leaves.entry(spec.foliage).or_insert_with(|| {
            // Sampled a mip or two soft anyway (foliage.gdshader), so a quarter of the 4K atlas is plenty.
            let image = library.image(&format!("generated/foliage/{}_color.webp", spec.foliage), 1024);
            image.map(|i| material::texture(device, queue, i, true))
        });
        let Some(picture) = picture.clone() else { continue };
        let mut trees = Vec::new();
        for v in 0..spec.variants {
            let path = format!("generated/trees/{}_{v}", spec.file);
            let Some(near) = library.model(&format!("{path}.glb")) else { continue };
            let mid = library.model(&format!("{path}_mid.glb"));
            let (lo, hi) = near.bounds();
            let level = |model: &assets::Model, from: f32, to: f32| -> Vec<Part> {
                model
                    .merged()
                    .iter()
                    .filter_map(|p| {
                        let bark = p.material.starts_with("bark");
                        let mesh = Mesh::flat(device, p, None)?;
                        let texture = if bark { white } else { &picture };
                        let material = material::material(device, layouts, sampler, params(spec, bark, from, to), texture, white);
                        Some(Part { mesh, material, bark })
                    })
                    .collect()
            };
            let (near_parts, mid_parts) = match &mid {
                Some(m) => (level(&near, 0.0, LOD_NEAR), level(m, LOD_NEAR, LOD_DISTANCE)),
                None => (level(&near, 0.0, LOD_DISTANCE), Vec::new()),
            };
            trees.push(Tree { near: near_parts, mid: mid_parts, height: hi.y - lo.y, bounds: (lo, hi) });
        }
        if !trees.is_empty() {
            out.insert(spec.kind, trees);
        }
    }
    out
}

fn params(spec: &Spec, bark: bool, from: f32, to: f32) -> Params {
    let shrub = spec.kind == SHRUB_KIND;
    let sway_height = if shrub { 2.0 } else { 12.0 };
    let lod = [from, to, LOD_MARGIN, sway_height];
    if bark {
        let c = material::linear(spec.bark);
        return Params { base: [c[0], c[1], c[2], 0.0], lod, third: [0.0, 0.0, 0.0, 0.8], ..Default::default() };
    }
    let t = material::linear(spec.tint);
    let leaf = material::linear([0.62, 0.74, 0.46]);
    let column = if spec.kind == POPLAR { [1.5, 3.0, 22.4] } else { [0.0; 3] };
    let flags = CROWN | if shrub { SHRUB } else { 0 };
    Params {
        base: [t[0], t[1], t[2], 0.0],
        // The species' green under the tint (foliage.gdshader's `leaf`).
        accent: [leaf[0], leaf[1], leaf[2], 0.0],
        shorts: [0.0, 0.0, 0.0, 0.45],
        lod,
        column: [column[0], column[1], column[2], flags as f32],
        ..Default::default()
    }
}

/// The app's placements of one tree kind and variant, scaled by `scale` so Zephyr World's model stands the app
/// model's height (world_view.gd's `_instances`), sorted into cells.
pub fn group(device: &wgpu::Device, kind: u8, variant: usize, placed: &[Mat4], scale: f32, height: f32) -> TreeGroup {
    let mut cells: HashMap<(i32, i32), Vec<Mat4>> = HashMap::new();
    for m in placed {
        let o = m.w_axis;
        let key = ((o.x / NEAR_CELL).floor() as i32, (o.z / NEAR_CELL).floor() as i32);
        cells.entry(key).or_default().push(*m * Mat4::from_scale(Vec3::splat(scale)));
    }
    let mut keys: Vec<_> = cells.keys().copied().collect();
    keys.sort();
    let (mut instances, mut out) = (Vec::new(), Vec::new());
    let (mut gmin, mut gmax) = (Vec3::MAX, Vec3::MIN);
    let tall = height * scale;
    for key in keys {
        let list = &cells[&key];
        let (mut min, mut max) = (Vec3::MAX, Vec3::MIN);
        for m in list {
            let o = m.w_axis.truncate();
            min = min.min(o);
            max = max.max(o);
        }
        // Crowns spread about a third of their height to each side.
        let spread = tall * 0.35 + 1.0;
        let (min, max) = (min - Vec3::new(spread, 1.0, spread), max + Vec3::new(spread, tall + 1.0, spread));
        gmin = gmin.min(min);
        gmax = gmax.max(max);
        out.push(Cell {
            first: instances.len() as u32,
            count: list.len() as u32,
            centre: (min + max) * 0.5,
            reach: ((max - min) * Vec3::new(0.5, 0.0, 0.5)).length(),
            min,
            max,
        });
        instances.extend(list.iter().map(|m| Instance { model: m.to_cols_array_2d() }));
    }
    let instances = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("trees"),
        contents: bytemuck::cast_slice(&instances),
        usage: wgpu::BufferUsages::VERTEX,
    });
    TreeGroup { kind, variant, instances, cells: out, min: gmin, max: gmax }
}
