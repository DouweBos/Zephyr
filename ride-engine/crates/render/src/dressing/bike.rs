//! bike_model.gd: make_bike.py's bike in place of the app's, the frame on the rider's body piece, the wheels on their
//! axles, the chainset on the bottom bracket and a shoe and pedal on each foot. Its shaders' colours are baked into the
//! vertices (the paint fading to its second colour toward the back, tan tyre walls), drawn as the app's rider parts are.

use std::collections::HashMap;

use glam::Vec3;

use super::rider::{Look, Paints};
use crate::lod::{self, Lod};
use crate::mesh::{GpuMesh, Material, Vertex};

/// A bike model's index lists, the same for every rider (only the paint in the vertices differs).
pub struct Shared {
    indices: wgpu::Buffer,
    count: u32,
    lods: Vec<Lod>,
}

fn share(device: &wgpu::Device, p: &assets::Primitive) -> Shared {
    use wgpu::util::DeviceExt;
    Shared {
        indices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("bike"),
            contents: bytemuck::cast_slice(&p.indices),
            usage: wgpu::BufferUsages::INDEX,
        }),
        count: p.indices.len() as u32,
        lods: lod::upload(device, &lod::simplify(&p.positions, &p.indices)),
    }
}

/// The rider's pieces (RiderAvatar.pieces): body, rear wheel, front wheel, crank, then thigh, shin and shoe per leg.
const PARTS: [(usize, &[&str]); 6] =
    [(0, &["frame"]), (1, &["wheel_rear"]), (2, &["wheel_front"]), (3, &["crank"]), (6, &["shoe", "pedal"]), (9, &["shoe", "pedal"])];
/// The pedal sits under the cleat.
const PEDAL: Vec3 = Vec3::new(0.0, -0.053, -0.08);
const FADES: [[f32; 3]; 3] = [[0.02, 0.02, 0.025], [0.95, 0.95, 0.94], [0.06, 0.08, 0.14]];

pub fn available(library: &assets::Library) -> bool {
    library.has("generated/bike/frame.glb")
}

fn srgb(linear: f32) -> f32 {
    if linear <= 0.003_130_8 { linear * 12.92 } else { 1.055 * linear.powf(1.0 / 2.4) - 0.055 }
}

fn from_linear(c: [f32; 3]) -> [f32; 3] {
    c.map(srgb)
}

fn unorm(c: [f32; 3]) -> [u8; 4] {
    let q = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u8;
    [q(c[0]), q(c[1]), q(c[2]), 255]
}

fn smoothstep(a: f32, b: f32, x: f32) -> f32 {
    let t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// Each piece's bike parts as GPU meshes, to add to the rider's pieces.
pub fn parts(
    device: &wgpu::Device,
    library: &assets::Library,
    shared: &mut HashMap<String, Vec<Shared>>,
    index: usize,
    paints: &Paints,
    look: Option<&Look>,
) -> Vec<(usize, GpuMesh)> {
    let paint = paints.paint;
    let mut fade = look.map_or(FADES[index % FADES.len()], |l| l.fade);
    let close = Vec3::from(fade).distance(Vec3::from(paint)) < 0.4;
    if look.is_none() && close {
        fade = [0.02, 0.02, 0.025];
    }
    let rims = look.map_or(50, |l| l.rims);
    let tan = look.map_or(index % 3 == 2, |l| l.tan_walls);
    let accent = paints.kit.get(&1).map_or([1.0; 3], |s| s.color);
    let colour = |material: &str, p: Vec3| -> [f32; 3] {
        match material {
            "bike_paint" => Vec3::from(paint).lerp(Vec3::from(fade), smoothstep(0.12, 0.42, p.z)).into(),
            "bike_carbon" | "shoe_sole" => from_linear([0.028; 3]),
            "bike_rim" => from_linear([0.02; 3]),
            "bike_tyre" => {
                let r = (p.y * p.y + p.z * p.z).sqrt();
                let crown = 1.0 - smoothstep(0.006, 0.009, p.x.abs());
                let wall = if tan { [0.42, 0.3, 0.17] } else { [0.028; 3] };
                let k = crown.max(if r < 0.315 { 1.0 } else { 0.0 });
                from_linear(Vec3::from(wall).lerp(Vec3::splat(0.022), k).into())
            }
            "bike_tape" => [0.03, 0.03, 0.032],
            "bike_rubber" => [0.035, 0.035, 0.038],
            "bike_saddle" => [0.03, 0.03, 0.033],
            "bike_metal" => [0.6, 0.6, 0.62],
            "bike_chain" => [0.35, 0.35, 0.36],
            "bike_ring" => [0.06, 0.06, 0.065],
            "bike_rotor" => [0.7, 0.7, 0.72],
            "bike_bottle" => paints.bottle,
            "shoe_upper" => paints.shoe,
            "shoe_dial" => [0.05, 0.05, 0.055],
            "shoe_accent" => accent,
            _ => [0.5; 3],
        }
    };
    let mut out = Vec::new();
    for (piece, names) in PARTS {
        for &name in names {
            let variant = if name.starts_with("wheel") && rims != 50 { format!("{name}_{rims}") } else { name.to_string() };
            let file = format!("generated/bike/{variant}.glb");
            let file = if library.has(&file) { file } else { format!("generated/bike/{name}.glb") };
            let Some(model) = library.model(&file) else { continue };
            let offset = if name == "pedal" { PEDAL } else { Vec3::ZERO };
            let merged = model.merged();
            let shared = shared.entry(file).or_insert_with(|| merged.iter().map(|p| share(device, p)).collect());
            for (p, s) in merged.iter().zip(shared.iter()) {
                if let Some(mesh) = gpu_mesh(device, p, s, offset, |at| unorm(colour(&p.material, at))) {
                    out.push((piece, mesh));
                }
            }
        }
    }
    out
}

fn gpu_mesh(device: &wgpu::Device, p: &assets::Primitive, shared: &Shared, offset: Vec3, paint: impl Fn(Vec3) -> [u8; 4]) -> Option<GpuMesh> {
    use wgpu::util::DeviceExt;
    if p.indices.is_empty() {
        return None;
    }
    let (mut min, mut max) = (Vec3::MAX, Vec3::MIN);
    let vertices: Vec<Vertex> = p
        .positions
        .iter()
        .enumerate()
        .map(|(i, &at)| {
            let local = Vec3::from(at);
            let position = local + offset;
            min = min.min(position);
            max = max.max(position);
            Vertex { position: position.into(), normal: p.normals.get(i).copied().unwrap_or([0.0, 1.0, 0.0]), uv: [0.0; 2], color: paint(local) }
        })
        .collect();
    Some(GpuMesh {
        vertices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("bike"),
            contents: bytemuck::cast_slice(&vertices),
            usage: wgpu::BufferUsages::VERTEX,
        }),
        indices: shared.indices.clone(),
        count: shared.count,
        material: Material::Rider,
        min: min.into(),
        max: max.into(),
        lods: shared.lods.clone(),
    })
}
