//! A Dutch smock mill's latticed sails, turned by Zephyr World at the hub; the mill itself is a modelled file (app
//! `WindmillModel.swift`). Sails face -z, the mill's ground at y = 0.

use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{PI, cosf, length, sinf, v3, Quat, V2, V3, M4};

pub const WINDMILL_CAP: f32 = 19.5;

/// Where the windshaft meets the sails, in the mill's frame: the sails turn about z through here.
pub fn windmill_hub() -> V3 {
    v3(0.0, WINDMILL_CAP + 1.2, -4.0)
}

/// `WorldMesh.transformed(_:offset:)`: rotated, then moved to `offset`.
pub fn transformed(mesh: &WorldMesh, rotation: M4, offset: V3) -> WorldMesh {
    let mut m = rotation;
    m.cols[3] = offset.extend(1.0);
    let mut out = WorldMesh::default();
    out.append(mesh, &m);
    out
}

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

crate::model!(
    /// `Scenery.windmillSails`: the four sails round the hub in the miller's rest position, two clothed, two bare.
    windmill_sails,
    make_windmill_sails()
);

fn make_windmill_sails() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    for k in 0..4 {
        let angle = k as f32 * PI / 2.0 + PI / 4.0;
        let along = v3(cosf(angle), sinf(angle), 0.0);
        let across = v3(-sinf(angle), cosf(angle), 0.0);
        let face = v3(0.0, 0.0, -0.45);
        add(&mut out.iron, beam(face, face + along * 13.5, 0.32));
        out.append(&sail(along, across, 11.1, k % 2 == 0), &M4::translation(face + along * 2.2));
    }
    out
}

/// One sail: a lattice of bars along the stock's trailing side and a narrow leading board; clothed ones carry cloth.
fn sail(along: V3, across: V3, length: f32, clothed: bool) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (start, width) = (V3::ZERO, 2.4f32);
    for offset in [0.25f32, width] {
        add(&mut out.wall, beam(start + across * offset, start + across * offset + along * length, 0.11));
    }
    add(&mut out.wall, beam(start - across * 0.25, start - across * 0.25 + along * length, 0.08));
    for bar in 0..=20 {
        let p = start + along * (bar as f32 / 20.0 * length);
        add(&mut out.wall, beam(p - across * 0.5, p + across * width, 0.07));
    }
    if clothed {
        let centre = start + along * (length * 0.52) + across * (width / 2.0 + 0.1) + v3(0.0, 0.0, -0.08);
        let rotation = M4::from_quat(Quat::angle_axis(along.y.atan2(along.x) - PI / 2.0, v3(0.0, 0.0, 1.0)));
        add(&mut out.wall, transformed(&WorldMesh::cuboid(V3::ZERO, v3(width - 0.2, length * 0.9, 0.04), V2::ZERO), rotation, centre));
    }
    out
}

/// A square timber from `a` to `b`.
pub fn beam(a: V3, b: V3, thickness: f32) -> WorldMesh {
    let d = b - a;
    let len = length(d);
    if len <= 1e-4 {
        return WorldMesh::default();
    }
    let rotation = M4::from_quat(Quat::from_to(v3(0.0, 1.0, 0.0), d / len));
    transformed(&WorldMesh::cuboid(V3::ZERO, v3(thickness, len, thickness), V2::ZERO), rotation, (a + b) / 2.0)
}
