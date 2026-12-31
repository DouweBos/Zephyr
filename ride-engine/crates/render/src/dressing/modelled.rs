//! Zephyr World's modelled scenery (decision 112, world/scripts/modelled.gd): every model the world places but its trees,
//! riders and life is a glTF file, standing in for the kind and variant its sidecar names (`"replaces": "house-2"`),
//! dressed in the world's own materials by their names and drawn near, mid or far by distance. The windmills' sails
//! turn about their hub (`sails_turn`).

use std::collections::HashMap;

use glam::Vec3;

use crate::mesh::{part_paint, GpuMesh, Material};
use crate::scene::Model;

/// The app's `SceneryKind` by raw value (the meshes crate's `SceneryKind` order).
const KINDS: [&str; 59] = [
    "broadleaf", "shrub", "conifer", "poplar", "rock", "house", "windmill", "lighthouse", "lampPost", "stoneWall", "railing",
    "kmMarker", "hairpinSign", "summitTower", "pier", "deck", "pylon", "cable", "belfry", "chapel", "beacon", "fort", "refuge",
    "marketHall", "sprintBanner", "climbBanner", "boat", "farHouse", "segmentBoard", "startLine", "finishLine", "quay", "parapet",
    "snowPole", "vineBlock", "tussock", "pool", "fan", "cow", "sheep", "sailboat", "flag", "bunting", "sails", "horse", "digit",
    "climbHouse", "farClimbHouse", "climbFeature", "snowBank", "serac", "harbourProp", "harbourLight", "seaLane", "birds",
    "kerbStone", "gatewayPost", "bollard", "nameSign",
];
/// The parked cars, camper and bikes the renderer sets behind the crowds (`setpieces`): no level places them, so their
/// raw value stays clear of the app's kinds.
pub const PARKED: u8 = 200;

/// The app's `SceneryKind` raw value for its name (`house`), as a sidecar's `replaces` names it.
pub fn kind(name: &str) -> Option<u8> {
    if name == "parked" {
        return Some(PARKED);
    }
    KINDS.iter().position(|k| *k == name).map(|k| k as u8)
}

/// The far tiles' kinds, drawn as the near kind's far level.
const FAR_KINDS: [(&str, &str); 2] = [("house", "farHouse"), ("climbHouse", "farClimbHouse")];

/// The windmills' sails (`sails-0`), their file's origin on the hub.
pub const SAILS: (u8, u8) = (43, 0);
/// How fast the sails go round in a working breeze, radians a second: about once in ten seconds.
const SAILS_SPEED: f32 = 0.6;

/// The sails' turn about their hub (the mill's z) at `seconds`.
pub fn sails_turn(seconds: f32) -> glam::Mat4 {
    glam::Mat4::from_rotation_z(-seconds * SAILS_SPEED)
}

/// A modelled model's lighter levels and the distances each gives way at (by its run's nearest point).
pub struct Levels {
    pub mid: Option<Model>,
    pub far: Option<Model>,
    pub near_end: f32,
    pub mid_end: f32,
}

impl Levels {
    /// Which level to draw at `distance`: 0 near, 1 mid, 2 far.
    pub fn pick(&self, distance: f32) -> usize {
        if distance < self.near_end {
            0
        } else if distance < self.mid_end || self.far.is_none() {
            if self.mid.is_some() { 1 } else { 0 }
        } else {
            2
        }
    }
}

/// A material name's paint and material, as modelled.gd's `material` maps them onto the app's parts for `kind`;
/// clay carries alpha's 16 so each building keeps one roof and brick shade (93b8646's `per_building`).
fn paint(kind: u8, variant: u8, name: &str) -> ([u8; 4], Material) {
    let (mut p, m) = mapped(kind, variant, name);
    if m == Material::Clay {
        p[3] |= 16;
    }
    (p, m)
}

fn mapped(kind: u8, variant: u8, name: &str) -> ([u8; 4], Material) {
    let plaster = |c: [f32; 3]| ([(c[0] * 255.0) as u8, (c[1] * 255.0) as u8, (c[2] * 255.0) as u8, 255], Material::Plaster);
    match name {
        // Trim is the walls' plaster left white (alpha 0), brick the clay's walls.
        "trim" => {
            let (p, m) = part_paint(kind, variant, "wall");
            ([p[0], p[1], p[2], 0], m)
        }
        "brick" => part_paint(kind, variant, "roof"),
        "timber" => part_paint(kind, variant, "trunk"),
        "thatch" => ([199, 184, 158, 255], Material::Bark),
        // A lit lantern or lamp globe: alpha 255 tells the glass to glow.
        "lantern" | "lamp" => ([230, 225, 210, 255], Material::Glass),
        "door" => plaster([0.5, 0.15, 0.12]),
        "shutter" => plaster([0.36, 0.5, 0.4]),
        "red" => plaster([0.8, 0.17, 0.13]),
        "signBlue" => ([28, 64, 140, 255], Material::Plain),
        // The seafront's palms and its beach huts' and gondolas' bold paint.
        "palmLeaf" => ([58, 124, 46, 255], Material::Plain),
        "palmStem" => ([108, 128, 52, 255], Material::Plain),
        "palmDead" => ([150, 112, 64, 255], Material::Plain),
        "palmTrunk" => ([142, 122, 98, 255], Material::Bark),
        "paintBlue" => ([40, 112, 196, 255], Material::Plain),
        "paintYellow" => ([238, 184, 44, 255], Material::Plain),
        // The app's lighthouse drew its lantern as "rock"; the modelled one has real stone.
        "rock" if KINDS.get(kind as usize) == Some(&"lighthouse") => part_paint(KINDS.iter().position(|k| *k == "house").unwrap() as u8, 0, "rock"),
        _ => part_paint(kind, variant, name),
    }
}

/// One level's file as the scene draws it for (`kind`, `variant`): its surfaces merged by paint and material.
pub fn dress(device: &wgpu::Device, library: &assets::Library, path: &str, kind: u8, variant: u8) -> Option<(Model, (Vec3, Vec3))> {
    let model = library.model(path)?;
    let bounds = model.bounds();
    let mut groups: Vec<(([u8; 4], Material), zwl::Mesh)> = Vec::new();
    for p in model.merged() {
        let look = paint(kind, variant, &p.material);
        let at = match groups.iter().position(|(l, _)| *l == look) {
            Some(i) => i,
            None => {
                groups.push((look, zwl::Mesh { positions: vec![], normals: vec![], uvs: vec![], indices: vec![] }));
                groups.len() - 1
            }
        };
        let mesh = &mut groups[at].1;
        let offset = mesh.positions.len() as u32;
        let n = p.positions.len();
        mesh.positions.extend_from_slice(&p.positions);
        mesh.normals.extend((0..n).map(|i| p.normals.get(i).copied().unwrap_or([0.0, 1.0, 0.0])));
        mesh.uvs.extend((0..n).map(|i| p.uvs.get(i).copied().unwrap_or_default()));
        mesh.indices.extend(p.indices.iter().map(|i| i + offset));
    }
    let parts = groups.into_iter().filter_map(|((paint, material), mesh)| GpuMesh::painted(device, &mesh, |_| paint, material)).collect();
    Some((Model { parts }, bounds))
}

/// Every modelled model by (kind, variant), with its lighter levels; a far kind holds the near kind's far level.
pub fn load(device: &wgpu::Device, library: &assets::Library) -> (HashMap<(u8, u8), Model>, HashMap<(u8, u8), Levels>) {
    let (mut models, mut levels) = (HashMap::new(), HashMap::new());
    for stem in assets::MODELLED {
        let Some(sidecar) = library.json(&format!("{stem}.json")) else { continue };
        let Some(replaces) = sidecar.get("replaces").and_then(|r| r.as_str()) else { continue };
        let Some((kind_name, variant)) = replaces.split_once('-') else { continue };
        let (Some(kind), Ok(variant)) = (kind(kind_name), variant.parse::<u8>()) else {
            log::warn!("{stem}: replaces an unknown model {replaces}");
            continue;
        };
        let Some((near, (lo, hi))) = dress(device, library, &format!("{stem}.glb"), kind, variant) else { continue };
        let mid = dress(device, library, &format!("{stem}_mid.glb"), kind, variant).map(|m| m.0);
        let far = dress(device, library, &format!("{stem}_far.glb"), kind, variant).map(|m| m.0);
        if let Some((_, far_kind)) = FAR_KINDS.iter().find(|(k, _)| *k == kind_name) {
            let far_kind = KINDS.iter().position(|k| k == far_kind).unwrap() as u8;
            if let Some(f) = dress(device, library, &format!("{stem}_far.glb"), far_kind, variant) {
                models.insert((far_kind, variant), f.0);
            }
        }
        // As modelled.gd: the near model out to a few times its size, the mid to some twenty, the far beyond.
        let radius = (hi - lo).length() / 2.0;
        let (near_end, mid_end) = ((radius * 6.0).clamp(45.0, 150.0), (radius * 22.0).clamp(160.0, 700.0));
        models.insert((kind, variant), near);
        levels.insert((kind, variant), Levels { mid, far, near_end, mid_end });
    }
    (models, levels)
}
