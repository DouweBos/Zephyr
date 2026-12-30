//! The island's life as still models in the tile's materials: fans, cows, sheep, horses, sailing boats, flags, bunting
//! and the windmills' sails; Zephyr World draws its own animated ones in their places (app `LifeScenery.swift`).

use super::farm_animals;
use super::windmill::{transformed, windmill_sails};
use crate::mesh::WorldMesh;
use crate::scenery::{Part, SceneryKind, SceneryMeshes};
use crate::simd::{v2, v3, v4, M4, Quat, V2, V3};

crate::models!(
    /// People in each of the eight builds Zephyr World has, by the clothes' colours the tile materials carry.
    fans,
    (0..8).map(fan).collect()
);
crate::models!(
    /// Each animal standing grazing, then lying down: Holstein, woolly and bay.
    cows,
    animal("cow", &[Part::Paint, Part::Iron, Part::Paint])
);
crate::models!(sheep, animal("sheep", &[Part::Paint, Part::Iron]));
crate::models!(horses, animal("horse", &[Part::Trunk, Part::Iron]));
crate::model!(sailboat, make_sailboat());
crate::models!(
    /// Sprint green, climb red and white, then four in the towns' colours.
    flags,
    (0..6).map(flag).collect()
);
crate::models!(
    /// A metre-wide string of pennants across the street, stretched to its width when placed.
    buntings,
    (0..3).map(bunting).collect()
);

/// `Scenery.lifeModels`: fans, animals, boats, flags, bunting and the windmills' sails, by kind.
pub fn life_models() -> Vec<(SceneryKind, &'static [SceneryMeshes])> {
    vec![
        (SceneryKind::Fan, fans()),
        (SceneryKind::Cow, cows()),
        (SceneryKind::Sheep, sheep()),
        (SceneryKind::Horse, horses()),
        (SceneryKind::Sailboat, std::slice::from_ref(sailboat())),
        (SceneryKind::Flag, flags()),
        (SceneryKind::Bunting, buntings()),
        (SceneryKind::Sails, std::slice::from_ref(windmill_sails())),
    ]
}

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

/// A standing figure, about 1.7 m: legs, a torso in a shirt colour, arms, head and hair.
fn fan(build: usize) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let height = [1.0f32, 0.95, 0.97, 1.04, 0.95, 0.78, 0.92, 1.06][build];
    let wide = [1.0f32, 0.9, 1.15, 0.92, 1.0, 0.8, 0.95, 1.2][build];
    let (mut body, mut skin, mut legs, mut hair) = (WorldMesh::default(), WorldMesh::default(), WorldMesh::default(), WorldMesh::default());
    for side in [-1.0f32, 1.0] {
        add(&mut legs, WorldMesh::tube(v3(0.1 * side * wide, 0.02, 0.0), v3(0.09 * side * wide, 0.86, 0.0), 0.075, 5));
        add(&mut body, WorldMesh::tube(v3(0.21 * side * wide, 1.38, 0.0), v3(0.25 * side * wide, 0.82, 0.02), 0.05, 5));
    }
    add(
        &mut body,
        WorldMesh::loft(
            &[v3(0.0, 0.84, 0.0), v3(0.0, 1.15, 0.0), v3(0.0, 1.42, 0.0)],
            &[v2(0.17 * wide, 0.11), v2(0.17 * wide, 0.12), v2(0.2 * wide, 0.11)],
            6,
            v3(0.0, 1.0, 0.0),
            V2::ZERO,
        ),
    );
    add(&mut skin, WorldMesh::ellipsoid(v3(0.0, 1.57, 0.0), v3(0.09, 0.115, 0.1), 4, 6, V2::ZERO, None));
    add(&mut hair, WorldMesh::ellipsoid(v3(0.0, 1.63, 0.015), v3(0.095, 0.07, 0.1), 3, 6, V2::ZERO, None));
    let scale = M4::diagonal(v4(1.0, height, 1.0, 1.0));
    let shirts = [Part::ClimbPaint, Part::Paint, Part::SprintPaint, Part::Roof, Part::ClimbPaint, Part::SprintPaint, Part::Paint, Part::Roof];
    out.part_mut(shirts[build]).append(&body, &scale);
    out.wall.append(&skin, &scale);
    out.iron.append(&legs, &scale);
    out.trunk.append(&hair, &scale);
    out
}

fn animal(name: &str, buckets: &[Part]) -> Vec<SceneryMeshes> {
    vec![farm_animals::meshes(name, buckets), farm_animals::meshes(&format!("{name}_lying"), buckets)]
}

/// A 9 m yacht under sail: white hull, mast and two sails, bow toward -z.
fn make_sailboat() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(
        &mut out.paint,
        WorldMesh::loft(
            &[v3(0.0, 0.3, 4.2), v3(0.0, 0.35, 1.5), v3(0.0, 0.4, -2.5), v3(0.0, 0.6, -4.5)],
            &[v2(0.9, 0.35), v2(1.4, 0.45), v2(1.3, 0.45), v2(0.1, 0.25)],
            8,
            v3(0.0, 1.0, 0.0),
            V2::ZERO,
        ),
    );
    add(&mut out.iron, WorldMesh::tube(v3(0.0, 0.5, -0.6), v3(0.0, 12.0, -0.6), 0.07, 5));
    let tilt = |angle: f32| M4::from_quat(Quat::angle_axis(angle, v3(1.0, 0.0, 0.0)));
    add(&mut out.paint, transformed(&WorldMesh::cuboid(v3(0.0, 6.6, 1.3), v3(0.03, 9.6, 3.6), V2::ZERO), tilt(-0.17), V3::ZERO));
    add(&mut out.paint, transformed(&WorldMesh::cuboid(v3(0.0, 5.6, -2.4), v3(0.03, 8.5, 2.6), V2::ZERO), tilt(0.2), V3::ZERO));
    out
}

/// A pole with a flag hanging from its top, flying along +x.
fn flag(colours: usize) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.iron, WorldMesh::tube(v3(0.0, 0.0, 0.0), v3(0.0, 4.2, 0.0), 0.035, 5));
    let cloth = WorldMesh::cuboid(v3(0.6, 3.75, 0.0), v3(1.2, 0.8, 0.02), V2::ZERO);
    let parts = [Part::SprintPaint, Part::ClimbPaint, Part::ClimbPaint, Part::Roof, Part::Paint, Part::SprintPaint];
    add(out.part_mut(parts[colours]), cloth);
    out
}

/// Pennants on a line across z from -1 to 1 (scaled to the street), sagging to 4.6 m in the middle.
fn bunting(scheme: usize) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let parts = [Part::ClimbPaint, Part::Paint, Part::SprintPaint, Part::Roof];
    let count = 14;
    for k in 0..count {
        let z = (k as f32 + 0.5) / count as f32 * 2.0 - 1.0;
        let sag = 5.4 - 0.8 * (1.0 - z * z);
        let mut pennant = WorldMesh::default();
        let n = v3(1.0, 0.0, 0.0);
        let a = pennant.vertex0(v3(0.0, sag, z - 0.05), n);
        let b = pennant.vertex0(v3(0.0, sag, z + 0.05), n);
        let c = pennant.vertex0(v3(0.0, sag - 0.32, z), n);
        pennant.triangle(a, b, c);
        pennant.triangle(a, c, b);
        add(out.part_mut(parts[(k + scheme) % parts.len()]), pennant);
    }
    out
}
