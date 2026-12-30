//! The harbour quays: a 6.5 m length of wall facing +x, plain, with a bollard or with a ladder (app `QuayScenery.swift`).

use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{v2, v3, M4, V2};

crate::models!(quays, (0..3).map(quay).collect());

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

fn quay(variant: usize) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (length, top) = (6.5f32, 1.25f32);
    add(&mut out.rock, WorldMesh::cuboid(v3(-1.2, (top - 3.2) / 2.0, 0.0), v3(2.4, top + 3.2, length), V2::ZERO));
    add(&mut out.rock, WorldMesh::cuboid(v3(-0.3, top + 0.08, 0.0), v3(0.9, 0.16, length + 0.02), V2::ZERO));
    // The paved quay behind it, flush with the coping, back to the street's pavement.
    add(&mut out.rock, WorldMesh::cuboid(v3(-4.9, top + 0.02, 0.0), v3(8.6, 0.36, length + 0.02), V2::ZERO));
    match variant {
        1 => add(
            &mut out.iron,
            WorldMesh::loft(
                &[v3(-0.55, top + 0.16, 0.0), v3(-0.55, top + 0.55, 0.0), v3(-0.55, top + 0.62, 0.0), v3(-0.55, top + 0.7, 0.0)],
                &[v2(0.16, 0.16), v2(0.12, 0.12), v2(0.2, 0.2), v2(0.17, 0.17)],
                10,
                v3(0.0, 1.0, 0.0),
                V2::ZERO,
            ),
        ),
        2 => {
            for s in [-1.0f32, 1.0] {
                add(&mut out.iron, WorldMesh::cuboid(v3(0.1, top - 1.4, s * 0.25), v3(0.06, 3.4, 0.06), V2::ZERO));
            }
            for k in 0..10 {
                add(&mut out.iron, WorldMesh::cuboid(v3(0.1, top - 2.9 + k as f32 * 0.32, 0.0), v3(0.05, 0.04, 0.5), V2::ZERO));
            }
        }
        _ => {}
    }
    out
}
