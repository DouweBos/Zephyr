//! Models on their own: asset files side by side on a patch of ground (or against the sky alone), under an hour and
//! weather, seen from an angle; what `zephyr-island assets snapshot` and the gallery's references are drawn with.

use crate::gpu::Gpu;
use glam::Vec3;
use std::path::{Path, PathBuf};

pub const ANGLES: [&str; 5] = ["front", "three-quarter", "side", "back", "top"];

pub enum Piece {
    /// A glTF file, dressed in the world's materials as for the kind and variant it stands in for.
    File { path: PathBuf, kind: u8, variant: u8 },
    /// A tree as the world grows it (broadleaf 0, shrub 1, conifer 2, poplar 3), its leaves and bark in their shaders.
    Tree { kind: u8, variant: u8 },
    /// A spectator or grazing animal as the island's life draws it (life.wgsl), by its kind and variant.
    Life { kind: u8, variant: u8 },
}

impl Piece {
    pub fn copy(&self) -> Piece {
        match self {
            Piece::File { path, kind, variant } => Piece::File { path: path.clone(), kind: *kind, variant: *variant },
            Piece::Tree { kind, variant } => Piece::Tree { kind: *kind, variant: *variant },
            Piece::Life { kind, variant } => Piece::Life { kind: *kind, variant: *variant },
        }
    }
}

pub struct Still {
    pub pieces: Vec<Piece>,
    pub angle: String,
    pub atmosphere: zwl::Atmosphere,
    /// A patch of ground under them, or the sky alone.
    pub ground: bool,
    pub size: (u32, u32),
    /// A tree level to show (near, mid or far): the camera stands inside its distance band (`tree_distance`), its lens
    /// narrowed to frame the pieces. None frames them at the usual 35°.
    pub level: Option<String>,
}

/// Where a tree's level shows alone: the full model with all of the tree inside LOD_NEAR, the mid model inside the
/// band past the crossover, the impostor past the mid model's margin.
pub fn tree_distance(level: &str, radius: f32) -> Option<f32> {
    use render::dressing::trees::{LOD_DISTANCE, LOD_MARGIN, LOD_NEAR};
    match level {
        "near" => Some((LOD_NEAR - radius - 0.5).max(radius * 1.05)),
        "mid" => Some((LOD_NEAR + LOD_MARGIN + LOD_DISTANCE) / 2.0 + 1.0),
        "far" => Some((LOD_DISTANCE + LOD_MARGIN) * 1.6),
        _ => None,
    }
}

/// A tree file's stem (`oak_1`) as the kind and the variant that pins its model (`trees::PINNED`).
pub fn tree(stem: &str) -> Option<(u8, u8)> {
    let (kind, model) = render::dressing::trees::by_file(stem)?;
    Some((kind, render::dressing::trees::PINNED + model))
}

/// A life file's stem (`cow_lying`, `person_3_film`) and gesture (clap, wave, cheer, flag) as the kind and variant
/// the world places: animals lie from variant 4, a fan's variant is its pose times 8 plus its build.
pub fn life(stem: &str, gesture: Option<&str>) -> Option<(u8, u8)> {
    let animal = |kind: u8, rest: &str| (rest.is_empty() || rest == "_lying").then_some((kind, if rest.is_empty() { 0 } else { 4 }));
    for (name, kind) in [("cow", 38), ("sheep", 39), ("horse", 44)] {
        if let Some(rest) = stem.strip_prefix(name) {
            return animal(kind, rest);
        }
    }
    let person = stem.strip_prefix("person_")?;
    let (build, pose) = match person.split_once('_') {
        _ if person.starts_with("shoulders") => (0, 7),
        _ if person == "runner" => (0, 8),
        Some((b, "crossed")) => (b.parse().ok()?, 4),
        Some((b, "film")) => (b.parse().ok()?, 5),
        Some((b, "shout")) => (b.parse().ok()?, 6),
        Some((b, "far")) => (b.parse().ok()?, 0),
        None => (person.parse().ok()?, 0),
        _ => return None,
    };
    let pose = match gesture {
        Some(g) if pose == 0 => ["clap", "wave", "cheer", "flag"].iter().position(|x| *x == g)? as u8,
        _ => pose,
    };
    Some((37, pose * 8 + build))
}

/// Yaw and pitch, degrees: front looks from +z, the model's facing in the world.
fn view(angle: &str) -> Result<(f32, f32), String> {
    Ok(match angle {
        "front" => (0.0, 8.0),
        "three-quarter" => (38.0, 16.0),
        "side" => (90.0, 8.0),
        "back" => (180.0, 8.0),
        "top" => (0.0, 82.0),
        _ => return Err(format!("angle is one of {}", ANGLES.join(", "))),
    })
}

/// A flat square of terrain `half` metres each way, on a 32 by 32 lattice.
fn ground(half: f32) -> zwl::Mesh {
    const N: usize = 32;
    let mut mesh = zwl::Mesh { positions: vec![], normals: vec![], uvs: vec![], indices: vec![] };
    for j in 0..=N {
        for i in 0..=N {
            let at = |k: usize| -half + 2.0 * half * k as f32 / N as f32;
            mesh.positions.push([at(i), 0.0, at(j)]);
            mesh.normals.push([0.0, 1.0, 0.0]);
            mesh.uvs.push([0.0, 0.0]);
        }
    }
    for j in 0..N as u32 {
        for i in 0..N as u32 {
            let a = j * (N as u32 + 1) + i;
            let b = a + N as u32 + 1;
            mesh.indices.extend([a, b, a + 1, a + 1, b, b + 1]);
        }
    }
    mesh
}

/// How high the stage stands, so the terrain shader paints grass rather than its beach.
const STAGE_Y: f32 = 20.0;

/// Where the ground stands under the row, about the pieces' origins: at them, unless a piece hangs about its origin
/// rather than standing on it (a crank, a wheel, a bird in flight: over a quarter of it below), then under the lowest.
pub fn floor(pieces: impl Iterator<Item = (f32, f32)>) -> f32 {
    pieces.filter(|&(lo, hi)| -lo > (hi - lo) * 0.25).map(|(lo, _)| lo).fold(0.0, f32::min)
}

/// Renders the still: the pieces in a row along x, framed whole from the angle.
pub fn render(gpu: &Gpu, assets: &Path, still: &Still) -> Result<image::RgbaImage, String> {
    let (device, queue) = (&gpu.device, &gpu.queue);
    let (yaw, pitch) = view(&still.angle)?;
    let library = assets::Library::from_dir(assets);
    let mut scene = render::Scene::default();
    if still.pieces.iter().any(|p| !matches!(p, Piece::File { .. })) {
        scene.set_assets(device, queue, assets::Library::from_dir(assets));
    }
    // Each piece's instance and its bounds about its own origin, which stands on the ground.
    let mut row: Vec<((u8, u8), Vec3, Vec3)> = Vec::new();
    for (n, piece) in still.pieces.iter().enumerate() {
        match piece {
            Piece::File { path, kind, variant } => {
                let name = path.to_string_lossy();
                let (model, (lo, hi)) = render::dressing::modelled::dress(device, &library, &name, *kind, *variant)
                    .ok_or_else(|| format!("{name}: not a model the renderer reads"))?;
                let key = (200 + n as u8, 0);
                scene.models.insert(key, model);
                row.push((key, lo, hi));
            }
            Piece::Tree { kind, variant } => {
                let h = render::dressing::trees::placed_height(*kind, *variant);
                row.push(((*kind, *variant), Vec3::new(-h * 0.3, 0.0, -h * 0.3), Vec3::new(h * 0.3, h, h * 0.3)));
            }
            Piece::Life { kind, variant } => {
                let (w, h) = if *kind == 37 { (0.35, 1.8) } else { (1.3, 1.6) };
                row.push(((*kind, *variant), Vec3::new(-w, 0.0, -w), Vec3::new(w, h, w)));
            }
        }
    }
    let widest = row.iter().map(|(_, lo, hi)| (hi - lo).max_element()).fold(1.0f32, f32::max);
    let floor = floor(row.iter().map(|(_, lo, hi)| (lo.y, hi.y)));
    let gap = 1.0 + widest * 0.25;
    let (mut x, mut instances) = (0.0, Vec::new());
    let (mut lo_all, mut hi_all) = (Vec3::splat(f32::MAX), Vec3::splat(f32::MIN));
    for (key, lo, hi) in &row {
        let mid = (*lo + *hi) / 2.0;
        let at = Vec3::new(x + (hi.x - lo.x) / 2.0 - mid.x, STAGE_Y, -mid.z);
        x += hi.x - lo.x + gap;
        lo_all = lo_all.min(at + lo.with_y(lo.y.max(floor)));
        hi_all = hi_all.max(at + *hi);
        let basis = [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]];
        instances.push(zwl::Instance { kind: key.0, variant: key.1, transform: zwl::Transform { basis, origin: at.to_array() } });
    }
    let center = (lo_all + hi_all) / 2.0;
    let radius = ((hi_all - lo_all).length() / 2.0).max(0.5);
    let empty = || zwl::Mesh { positions: vec![], normals: vec![], uvs: vec![], indices: vec![] };
    let terrain = if still.ground { ground(radius * 6.0 + 40.0) } else { empty() };
    let mut terrain = terrain;
    for p in &mut terrain.positions {
        p[0] += center.x;
        p[1] += STAGE_Y + floor;
        p[2] += center.z;
    }
    let key = zwl::TileKey { level: 0, x: 0, y: 0 };
    scene.apply(device, queue, zwl::Message::Tile(zwl::Tile { key, terrain, road: empty(), water: empty(), instances }));
    scene.apply(device, queue, zwl::Message::Atmosphere(still.atmosphere.clone()));

    let aspect = still.size.0 as f32 / still.size.1 as f32;
    let (fov, distance) = match still.level.as_deref().and_then(|l| tree_distance(l, radius)) {
        None => {
            let half = 17.5f32.to_radians();
            let fit = half.min((half.tan() * aspect).atan());
            (35.0f32, radius / fit.sin())
        }
        Some(d) => {
            // The narrowest lens that still holds the whole of them, on the frame's shorter side.
            let d = d.max(radius * 1.02);
            let fit = (radius / d).asin();
            let half = if aspect < 1.0 { (fit.tan() / aspect).atan() } else { fit };
            ((half * 2.0).to_degrees().clamp(2.0, 120.0), d)
        }
    };
    let (yaw, pitch) = (yaw.to_radians(), pitch.to_radians());
    let eye = center + Vec3::new(yaw.sin() * pitch.cos(), pitch.sin(), yaw.cos() * pitch.cos()) * distance;
    scene.camera = render::Camera { transform: glam::camera::rh::view::look_at_mat4(eye, center, Vec3::Y).inverse(), field_of_view: fov };
    scene.focus = center;

    let mut renderer = gpu.renderer();
    renderer.ground_cover = false;
    let target = gpu.target(still.size);
    let target_view = target.create_view(&Default::default());
    // The temporal resolve settles over the jitter's cycle.
    for _ in 0..24 {
        renderer.render(device, queue, &scene, &target_view, still.size);
    }
    gpu.wait();
    gpu.read_back(&target, still.size)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tree_files_name_the_kind_and_variant_the_world_places() {
        let pinned = render::dressing::trees::PINNED;
        assert_eq!(tree("oak_0"), Some((0, pinned)));
        assert_eq!(tree("beech_1"), Some((0, pinned + 3)));
        assert_eq!(tree("poplar_1"), Some((3, pinned + 1)));
        assert_eq!(tree("pine_0"), Some((2, pinned + 3)));
        assert_eq!(tree("shrub_0_mid"), None);
    }

    #[test]
    fn life_files_name_the_kind_and_variant_the_world_places() {
        assert_eq!(life("cow", None), Some((38, 0)));
        assert_eq!(life("sheep_lying", None), Some((39, 4)));
        assert_eq!(life("person_3", Some("flag")), Some((37, 3 * 8 + 3)));
        assert_eq!(life("person_2_film", None), Some((37, 5 * 8 + 2)));
        assert_eq!(life("person_runner", None), Some((37, 8 * 8)));
        assert_eq!(life("yacht_moored", None), None);
    }

    #[test]
    fn the_ground_drops_under_a_model_centred_on_its_origin() {
        // A house sunk on its plinth stands on the ground; a wheel centred on its hub has the ground under it.
        assert_eq!(floor([(-0.4, 9.0)].into_iter()), 0.0);
        assert_eq!(floor([(-0.4, 9.0), (-0.35, 0.35)].into_iter()), -0.35);
    }
}
