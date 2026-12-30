//! Parapets, barriers, walls and snow poles along the roads (app `RoadEdges.swift`'s models). Each along +x.

use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{v3, M4, V2, V3};

crate::models!(parapets, vec![stone_parapet(), wooden_barrier(), coast_wall(), low_parapet(), low_parapet()]);
crate::model!(snow_pole, make_snow_pole());

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

fn cuboid(center: V3, size: V3) -> WorldMesh {
    WorldMesh::cuboid(center, size, V2::ZERO)
}

/// 3 m of mortared stone with a capping course, a touch longer than the 3 m spacing so bends leave no gap.
fn stone_parapet() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.rock, cuboid(v3(0.0, 0.2, 0.0), v3(3.08, 1.0, 0.45)));
    add(&mut out.wall, cuboid(v3(0.0, 0.74, 0.0), v3(3.12, 0.09, 0.55)));
    out
}

/// 3 m of knee-high dry stone with a flat capping.
fn low_parapet() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.rock, cuboid(v3(0.0, 0.05, 0.0), v3(3.08, 0.6, 0.5)));
    add(&mut out.rock, cuboid(v3(0.0, 0.4, 0.0), v3(3.12, 0.1, 0.56)));
    out
}

/// A 3 m bay of timber guard rail: a post at one end, a half-log rail and a lower board.
fn wooden_barrier() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.trunk, cuboid(v3(-1.4, 0.2, 0.0), v3(0.16, 1.2, 0.16)));
    let rail = WorldMesh::loft(&[v3(-1.5, 0.68, 0.0), v3(1.5, 0.68, 0.0)], &[V2::splat(0.11), V2::splat(0.11)], 6, v3(0.0, 1.0, 0.0), V2::ZERO);
    add(&mut out.trunk, rail);
    add(&mut out.trunk, cuboid(v3(0.0, 0.36, 0.02), v3(3.0, 0.18, 0.06)));
    out
}

/// 3 m of low sea wall, its top rounded off and whitewashed.
fn coast_wall() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.rock, cuboid(v3(0.0, 0.05, 0.0), v3(3.0, 0.9, 0.5)));
    add(&mut out.wall, cuboid(v3(0.0, 0.55, 0.0), v3(3.02, 0.12, 0.58)));
    out
}

/// A snow pole: 2.6 m of post banded red and white so ploughs find the road's edge.
fn make_snow_pole() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    for band in 0..6 {
        let piece = cuboid(v3(0.0, band as f32 * 0.42 + 0.21, 0.0), v3(0.07, 0.42, 0.07));
        if band % 2 == 0 {
            add(&mut out.paint, piece);
        } else {
            add(&mut out.climb_paint, piece);
        }
    }
    out
}
