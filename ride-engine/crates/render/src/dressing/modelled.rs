//! Zephyr World's modelled scenery (decision 112, world/scripts/modelled.gd): every model the world places but its trees,
//! riders and life is a glTF file, standing in for the kind and variant its sidecar names (`"replaces": "house-2"`),
//! dressed in the world's own materials by their names and drawn near, mid or far by distance. The windmills' sails
//! turn about their hub (`sails_turn`).

use std::collections::HashMap;

use glam::Vec3;

use crate::mesh::{part_paint, GpuMesh, Material};
use crate::scene::Model;

/// The app's `SceneryKind` by raw value (the meshes crate's `SceneryKind` order).
const KINDS: [&str; 78] = [
    "broadleaf", "shrub", "conifer", "poplar", "rock", "house", "windmill", "lighthouse", "lampPost", "stoneWall", "railing",
    "kmMarker", "hairpinSign", "summitTower", "pier", "deck", "pylon", "cable", "belfry", "chapel", "beacon", "fort", "refuge",
    "marketHall", "sprintBanner", "climbBanner", "boat", "farHouse", "segmentBoard", "startLine", "finishLine", "quay", "parapet",
    "snowPole", "vineBlock", "tussock", "pool", "fan", "cow", "sheep", "sailboat", "flag", "bunting", "sails", "horse", "digit",
    "climbHouse", "farClimbHouse", "climbFeature", "snowBank", "serac", "harbourProp", "harbourLight", "seaLane", "birds",
    "kerbStone", "gatewayPost", "bollard", "nameSign", "portal", "portalVeil", "lockWall", "lockGate", "lockHouse",
    "farmCourt", "villageChurch", "waysideCross", "castleRuin", "marlCave",
    "tunnelPortal", "tunnelLining", "tunnelLamp",
    "fieldGate", "cattleGrid", "ford", "trailSign", "fireBarrier", "cairn",
];
/// The parked cars, camper and bikes the renderer sets behind the crowds (`setpieces`): no level places them, so their
/// raw value stays clear of the app's kinds.
pub const PARKED: u8 = 200;
/// The ferris wheel's turning parts the renderer hangs on each wheel's stand: its wheel (0) and gondolas (1 to 3).
pub const FERRIS: u8 = 202;

/// The app's `SceneryKind` raw value for its name (`house`), as a sidecar's `replaces` names it.
pub fn kind(name: &str) -> Option<u8> {
    match name {
        "parked" => return Some(PARKED),
        "ferris" => return Some(FERRIS),
        _ => {}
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

/// A ferris wheel's stand (`harbourProp-11`), and its hub's height, rim radius and gondolas, as
/// `world/tools/scenery_seafront.py` builds them.
pub const FERRIS_STAND: (u8, u8) = (51, 11);
const FERRIS_HUB: f32 = 15.0;
const FERRIS_RADIUS: f32 = 12.0;
const GONDOLAS: usize = 12;
/// A ferris wheel goes round about once in four minutes, radians a second.
const FERRIS_SPEED: f32 = 0.026;

/// How a part placed at its stand moves with the frame's clock.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Turn {
    /// A windmill's sails round their hub.
    Sails,
    /// A ferris wheel round its hub, about x.
    Wheel,
    /// A gondola hung from the rim this far round: carried round with the wheel and never tipped.
    Gondola(f32),
}

impl Turn {
    /// Where the part stands `seconds` in, from its stand (the hub, for a wheel's parts).
    pub fn at(self, stand: glam::Mat4, seconds: f32) -> glam::Mat4 {
        match self {
            Turn::Sails => stand * sails_turn(seconds),
            Turn::Wheel => stand * glam::Mat4::from_rotation_x(seconds * FERRIS_SPEED),
            Turn::Gondola(phase) => {
                let a = phase + seconds * FERRIS_SPEED;
                stand * glam::Mat4::from_translation(Vec3::new(0.0, a.cos() * FERRIS_RADIUS, a.sin() * FERRIS_RADIUS))
            }
        }
    }
}

/// A tile's turning parts, in the order they're placed: each windmill's sails as the level placed them, and for each
/// ferris wheel's stand its wheel and gondolas, added to `instances` at their hub and rim.
pub fn turning(instances: &mut Vec<zwl::Instance>) -> Vec<((u8, u8), glam::Mat4, Turn)> {
    let mut out: Vec<((u8, u8), glam::Mat4, Turn)> =
        instances.iter().filter(|i| (i.kind, i.variant) == SAILS).map(|i| (SAILS, glam::Mat4::from_cols_array_2d(&i.transform.to_cols()), Turn::Sails)).collect();
    let stands: Vec<glam::Mat4> = instances.iter().filter(|i| (i.kind, i.variant) == FERRIS_STAND).map(|i| glam::Mat4::from_cols_array_2d(&i.transform.to_cols())).collect();
    for stand in stands {
        let hub = stand * glam::Mat4::from_translation(Vec3::Y * FERRIS_HUB);
        out.push(((FERRIS, 0), hub, Turn::Wheel));
        for k in 0..GONDOLAS {
            out.push(((FERRIS, 1 + (k % 3) as u8), hub, Turn::Gondola(k as f32 / GONDOLAS as f32 * std::f32::consts::TAU)));
        }
    }
    for &(model, stand, turn) in out.iter().filter(|t| t.0 .0 == FERRIS) {
        let m = turn.at(stand, 0.0);
        let transform = zwl::Transform { basis: [m.x_axis.truncate().into(), m.y_axis.truncate().into(), m.z_axis.truncate().into()], origin: m.w_axis.truncate().into() };
        instances.push(zwl::Instance { kind: model.0, variant: model.1, transform });
    }
    out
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
        p[3] |= 16 | if limburg(kind, variant) { 32 } else { 0 };
    }
    (p, m)
}

/// Heuvelland's buildings: the Limburg houses (house 16 to 18, near and far) and the kinds only it has.
fn limburg(kind: u8, variant: u8) -> bool {
    let name = KINDS.get(kind as usize).copied().unwrap_or("");
    (matches!(name, "house" | "farHouse") && (16..=18).contains(&variant))
        || matches!(name, "farmCourt" | "villageChurch" | "waysideCross" | "castleRuin" | "marlCave")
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
        // A ford's sheet over its stones: drawn as still water (uvs (0, 0): no flow, no shoaling).
        "water" => ([200, 255, 255, 255], Material::Water),
        // Heuvelland's cream marl (never limewashed), tarred vakwerk oak, and slate (clay's palette 2; Limburg's is
        // grey-blue, its pantiles orange or red village by village).
        "marl" => plaster([1.0, 0.97, 0.86]),
        "oak" => ([40, 35, 31, 255], Material::Plain),
        "anthracite" => ([255, 255, 255, 128], Material::Clay),
        // Turf and ivy on Heuvelland's caves and ruins: the meadow's green, not the stand-in trees' bright leaves.
        "leaves" | "foliage" if limburg(kind, variant) => ([62, 92, 30, 255], Material::Foliage),
        // A lit lantern or lamp globe: alpha 255 tells the glass to glow.
        // A masonry tunnel's sodium lanterns burn amber.
        "lamp" if KINDS.get(kind as usize) == Some(&"tunnelLamp") && variant == 1 => ([255, 168, 64, 255], Material::Glass),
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
        // The promenade's benches: a deep park green on their cast ends.
        "bench" => ([34, 84, 56, 255], Material::Plain),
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn heuvellands_marl_oak_and_slate_keep_their_own_paint_on_a_house() {
        let house = kind("house").unwrap();
        let (marl, m) = paint(house, 16, "marl");
        assert_eq!((m, marl[3]), (Material::Plaster, 255), "marl is never limewashed");
        assert!(marl[0] > marl[2], "marl is a warm cream");
        let (oak, m) = paint(house, 16, "oak");
        assert!(m == Material::Plain && oak[0] < 60, "vakwerk oak is near black");
        let (slate, m) = paint(house, 16, "anthracite");
        assert_eq!(m, Material::Clay);
        assert_eq!((slate[3] / 64, slate[3] & 48), (2, 48), "Limburg slate, the building's own");
        let (tiles, _) = paint(kind("farmCourt").unwrap(), 0, "brick");
        assert_eq!(tiles[3] & 32, 32, "a farm court's pantiles are Limburg's");
        let (plain, _) = paint(house, 3, "roof");
        assert_eq!(plain[3] & 32, 0, "other houses keep their island's tiles");
        let (turf, _) = paint(kind("marlCave").unwrap(), 0, "leaves");
        assert!(turf[1] < 120, "a cave's turf is the meadow's green, not a bright leaf");
    }

    #[test]
    fn a_ferris_wheels_gondolas_ride_its_rim_upright_as_it_turns() {
        let stand = glam::Mat4::from_rotation_y(0.7) * glam::Mat4::from_translation(Vec3::new(5.0, 2.0, -3.0));
        let hub = stand * glam::Mat4::from_translation(Vec3::Y * FERRIS_HUB);
        let centre = hub.w_axis.truncate();
        for seconds in [0.0, 17.0, 95.0] {
            let wheel = Turn::Wheel.at(hub, seconds);
            assert!((wheel.w_axis.truncate() - centre).length() < 1e-4, "the wheel turns about its hub");
            assert!((wheel.transform_vector3(Vec3::X) - hub.transform_vector3(Vec3::X)).length() < 1e-4, "about its axle");
            for k in 0..GONDOLAS {
                let g = Turn::Gondola(k as f32 / GONDOLAS as f32 * std::f32::consts::TAU).at(hub, seconds);
                assert!(((g.w_axis.truncate() - centre).length() - FERRIS_RADIUS).abs() < 1e-3, "on the rim");
                assert!((g.transform_vector3(Vec3::Y) - Vec3::Y).length() < 1e-4, "hanging upright");
            }
        }
        let (a, b) = (Turn::Gondola(0.0).at(hub, 0.0), Turn::Gondola(0.0).at(hub, 60.0));
        assert!((a.w_axis - b.w_axis).length() > 1.0, "a minute on, it has gone round");
    }

    /// The renderer keeps its own copies of the kinds' names and raw values; a kind added to the enum shifts them all.
    #[test]
    fn the_kinds_match_the_meshes_crates() {
        use meshes::scenery::{SceneryKind as K, KIND_NAMES};
        assert_eq!(KINDS, KIND_NAMES);
        use crate::mesh::kind;
        let pinned = [
            (kind::PORTAL_VEIL, K::PortalVeil),
            (kind::LOCK_WALL, K::LockWall),
            (kind::LOCK_GATE, K::LockGate),
            (kind::TUNNEL_PORTAL, K::TunnelPortal),
            (kind::TUNNEL_LINING, K::TunnelLining),
        ];
        for (raw, k) in pinned {
            assert_eq!(raw, k as u8, "{k:?}");
        }
    }

    #[test]
    fn each_ferris_stand_gets_a_wheel_and_its_gondolas() {
        let stand = zwl::Instance { kind: FERRIS_STAND.0, variant: FERRIS_STAND.1, transform: zwl::Transform { basis: [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]], origin: [10.0, 1.0, 4.0] } };
        let mut instances = vec![stand];
        let turning = turning(&mut instances);
        assert_eq!(turning.len(), 1 + GONDOLAS);
        assert_eq!(instances.len(), 2 + GONDOLAS, "the wheel and gondolas join the tile's instances");
        assert_eq!(instances.iter().filter(|i| i.kind == FERRIS).count(), 1 + GONDOLAS);
    }
}
