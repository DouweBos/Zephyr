//! bike_model.gd: make_bike.py's bike in place of the app's, the frame on the rider's body piece, the wheels on their
//! axles, the chainset on the bottom bracket and a shoe and pedal on each foot. Its shaders' colours are baked into the
//! vertices (the paint fading to its second colour toward the back, tan tyre walls), drawn as the app's rider parts are.

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, LazyLock, Mutex, OnceLock};

use glam::Vec3;

use super::rider::{Look, Paints};
use crate::lod::{self, Lod};
use crate::mesh::{GpuMesh, Material, Vertex};

/// A bike piece's index lists, the same for every rider (only the paint in the vertices differs).
pub struct Shared {
    indices: wgpu::Buffer,
    count: u32,
    lods: Vec<Lod>,
}

/// Each primitive's coarser index lists (`lod::simplify`).
type Levels = Arc<Vec<Vec<lod::Level>>>;

/// Each bike file's levels, simplified once per process (a tenth of a second for them all): every engine shares them.
static SIMPLIFIED: LazyLock<Mutex<HashMap<PathBuf, Arc<OnceLock<Levels>>>>> = LazyLock::new(Default::default);

fn levels(library: &assets::Library, file: &str, merged: &[assets::Primitive]) -> Levels {
    let simplify = || Arc::new(merged.iter().map(|p| lod::simplify(&p.positions, &p.indices)).collect());
    match library.path(file) {
        Some(path) => SIMPLIFIED.lock().unwrap_or_else(|e| e.into_inner()).entry(path).or_default().clone().get_or_init(simplify).clone(),
        None => simplify(),
    }
}

/// Simplifies every bike file side by side, ahead of the riders' first dressing.
#[cfg(not(target_arch = "wasm32"))]
pub fn prepare(library: &assets::Library) {
    std::thread::scope(|s| {
        for file in assets::FILES.iter().filter(|f| f.starts_with("generated/bike/")) {
            s.spawn(move || {
                if let Some(model) = library.model(file) {
                    levels(library, file, &model.merged());
                }
            });
        }
    });
}

/// The rider's pieces (RiderAvatar.pieces): body, rear wheel, front wheel, crank, then thigh, shin and shoe per leg.
const PARTS: [(usize, &[&str]); 6] =
    [(0, &["frame"]), (1, &["wheel_rear"]), (2, &["wheel_front"]), (3, &["crank"]), (6, &["shoe", "pedal"]), (9, &["shoe", "pedal"])];
/// The pedal sits under the cleat.
const PEDAL: Vec3 = Vec3::new(0.0, -0.053, -0.08);
const FADES: [[f32; 3]; 3] = [[0.02, 0.02, 0.025], [0.95, 0.95, 0.94], [0.06, 0.08, 0.14]];

/// The frame model files by `Look::frame_model`: the Allround, the Ascent's round tubes, the Gale's deep aero tubes,
/// the gravel frame's compact round tubes.
const FRAMES: [&str; 4] = ["frame", "frame_climb", "frame_aero", "frame_gravel"];
/// The gravel frame rides its own wheels, 40 mm knobbed tyres on shallow rims, whatever rims the look picked.
const GRAVEL_FRAME: u8 = 3;

/// The file a bike part is drawn from: the frame by model, the wheels by rim depth, falling back to the standard part.
fn part_file(library: &assets::Library, name: &str, rims: u32, frame_model: u8) -> String {
    let variant = match name {
        "frame" => FRAMES.get(frame_model as usize).copied().unwrap_or("frame").to_string(),
        _ if name.starts_with("wheel") && frame_model == GRAVEL_FRAME => format!("{name}_gravel"),
        _ if name.starts_with("wheel") && rims != 50 => format!("{name}_{rims}"),
        _ => name.to_string(),
    };
    let file = format!("generated/bike/{variant}.glb");
    if library.has(&file) { file } else { format!("generated/bike/{name}.glb") }
}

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
    shared: &mut HashMap<String, Shared>,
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
    let frame_model = look.map_or(0, |l| l.frame_model);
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
        // All of a piece's files and materials in one mesh: a draw per piece, not one per material.
        let files: Vec<(String, Vec3)> = names
            .iter()
            .map(|&name| (part_file(library, name, rims, frame_model), if name == "pedal" { PEDAL } else { Vec3::ZERO }))
            .filter(|(file, _)| library.has(file))
            .collect();
        let models: Vec<(Vec<assets::Primitive>, Vec3, Levels)> = files
            .iter()
            .filter_map(|(file, offset)| {
                let merged = library.model(file)?.merged();
                let levels = levels(library, file, &merged);
                Some((merged, *offset, levels))
            })
            .collect();
        let key = files.iter().map(|f| f.0.as_str()).collect::<Vec<_>>().join("|");
        let shared = shared.entry(key).or_insert_with(|| share(device, &models));
        let painted = models.iter().flat_map(|(merged, offset, _)| {
            merged.iter().flat_map(move |p| (0..p.positions.len()).map(move |i| (p, i, *offset)))
        });
        if let Some(mesh) = gpu_mesh(device, painted, shared, |p, at| unorm(colour(&p.material, at))) {
            out.push((piece, mesh));
        }
    }
    out
}

/// A piece's primitives' index lists end to end, and its levels, so the piece draws as its primitives would apart.
fn share(device: &wgpu::Device, models: &[(Vec<assets::Primitive>, Vec3, Levels)]) -> Shared {
    use wgpu::util::DeviceExt;
    let mut parts: Vec<(u32, &[u32], &[lod::Level])> = Vec::new();
    let mut base = 0u32;
    for (merged, _, levels) in models {
        for (p, l) in merged.iter().zip(levels.iter()) {
            parts.push((base, &p.indices, l));
            base += p.positions.len() as u32;
        }
    }
    let join = |pick: &dyn Fn(&[u32], &[lod::Level]) -> Vec<u32>| -> Vec<u32> {
        parts.iter().flat_map(|(base, whole, levels)| pick(whole, levels).into_iter().map(move |i| i + base)).collect()
    };
    let whole = join(&|whole, _| whole.to_vec());
    // A level at each distance some primitive's own level comes in from (those within a sixth of each other as one,
    // at the farther), each primitive at the level it would draw there alone.
    let mut froms: Vec<f32> = parts.iter().flat_map(|p| p.2.iter().map(|l| l.from)).collect();
    froms.sort_by(f32::total_cmp);
    let mut steps: Vec<f32> = Vec::new();
    for f in froms {
        match steps.last_mut() {
            Some(last) if f <= *last * 1.15 => *last = f,
            _ => steps.push(f),
        }
    }
    let mut levels: Vec<lod::Level> = Vec::new();
    for from in steps {
        fn at(own: &[lod::Level], from: f32) -> Option<&lod::Level> {
            own.iter().rev().find(|l| l.from <= from)
        }
        let error = parts.iter().filter_map(|p| at(p.2, from)).map(|l| l.error).fold(0.0, f32::max);
        let indices = join(&|whole, own| at(own, from).map_or_else(|| whole.to_vec(), |l| l.indices.clone()));
        levels.push(lod::Level { indices, from, error });
    }
    Shared {
        indices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("bike"),
            contents: bytemuck::cast_slice(&whole),
            usage: wgpu::BufferUsages::INDEX,
        }),
        count: whole.len() as u32,
        lods: lod::upload(device, &levels),
    }
}

fn gpu_mesh<'a>(
    device: &wgpu::Device,
    vertices: impl Iterator<Item = (&'a assets::Primitive, usize, Vec3)>,
    shared: &Shared,
    paint: impl Fn(&assets::Primitive, Vec3) -> [u8; 4],
) -> Option<GpuMesh> {
    use wgpu::util::DeviceExt;
    if shared.count == 0 {
        return None;
    }
    let (mut min, mut max) = (Vec3::MAX, Vec3::MIN);
    let vertices: Vec<Vertex> = vertices
        .map(|(p, i, offset)| {
            let local = Vec3::from(p.positions[i]);
            let position = local + offset;
            min = min.min(position);
            max = max.max(position);
            Vertex { position: position.into(), normal: p.normals.get(i).copied().unwrap_or([0.0, 1.0, 0.0]), uv: [0.0; 2], color: paint(p, local) }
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_look_picks_its_frame_model_and_rims_falling_back_to_the_standard_parts() {
        let assets = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../world/assets");
        let library = assets::Library::from_dir(assets);
        assert_eq!(part_file(&library, "frame", 50, 0), "generated/bike/frame.glb");
        assert_eq!(part_file(&library, "frame", 50, 1), "generated/bike/frame_climb.glb");
        assert_eq!(part_file(&library, "frame", 50, 2), "generated/bike/frame_aero.glb");
        assert_eq!(part_file(&library, "frame", 50, 9), "generated/bike/frame.glb", "an unknown model rides the Allround");
        assert_eq!(part_file(&library, "wheel_rear", 80, 2), "generated/bike/wheel_rear_80.glb");
        assert_eq!(part_file(&library, "frame", 50, 3), "generated/bike/frame_gravel.glb");
        assert_eq!(part_file(&library, "wheel_front", 80, 3), "generated/bike/wheel_front_gravel.glb", "the gravel frame's own wheels");
        assert_eq!(part_file(&library, "crank", 30, 1), "generated/bike/crank.glb");
    }
}
