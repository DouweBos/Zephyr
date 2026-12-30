//! A Dutch smock mill: brick base, a stage round it, a thatched octagonal smock, a boat-shaped cap and the tail pole;
//! its sails are a model of their own, turned at the hub (app `WindmillModel.swift`). Sails face -z.

use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{PI, cosf, length, sinf, v2, v3, Quat, V2, V3, M4};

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

fn loft(path: &[V3], radii: &[V2], sides: usize) -> WorldMesh {
    WorldMesh::loft(path, radii, sides, v3(0.0, 1.0, 0.0), V2::ZERO)
}

pub fn make_windmill() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (stage, cap_base) = (6.0f32, WINDMILL_CAP);
    // Brick base, two storeys, with a door and windows in white frames.
    add(&mut out.rock, loft(&[v3(0.0, -0.6, 0.0), v3(0.0, stage, 0.0)], &[v2(4.6, 4.6), v2(4.3, 4.3)], 8));
    for k in 0..4 {
        let angle = k as f32 * PI / 2.0 + PI / 8.0;
        let normal = v3(sinf(angle), 0.0, cosf(angle));
        let y = if k == 0 { 1.2 } else { 3.6 };
        let size = if k == 0 { v3(1.6, 2.4, 0.2) } else { v3(1.0, 1.3, 0.2) };
        let frame = WorldMesh::cuboid(V3::ZERO, size + v3(0.3, 0.3, 0.0), V2::ZERO);
        add(&mut out.wall, transformed(&frame, facing(normal), normal * 4.4 + v3(0.0, y, 0.0)));
        add(&mut out.glass, transformed(&WorldMesh::cuboid(V3::ZERO, size, V2::ZERO), facing(normal), normal * 4.5 + v3(0.0, y, 0.0)));
    }
    // The stage: a wooden deck on struts, railed, where the miller sets the sails.
    add(&mut out.trunk, loft(&[v3(0.0, stage, 0.0), v3(0.0, stage + 0.3, 0.0)], &[v2(7.0, 7.0), v2(7.0, 7.0)], 8));
    for k in 0..8 {
        let angle = k as f32 * PI / 4.0;
        let rim = v3(sinf(angle), 0.0, cosf(angle));
        add(&mut out.trunk, beam(rim * 4.3 + v3(0.0, stage - 2.6, 0.0), rim * 6.6 + v3(0.0, stage, 0.0), 0.22));
        add(&mut out.trunk, beam(rim * 6.8 + v3(0.0, stage + 0.3, 0.0), rim * 6.8 + v3(0.0, stage + 1.3, 0.0), 0.14));
        let next = v3(sinf(angle + PI / 4.0), 0.0, cosf(angle + PI / 4.0));
        add(&mut out.trunk, beam(rim * 6.8 + v3(0.0, stage + 1.25, 0.0), next * 6.8 + v3(0.0, stage + 1.25, 0.0), 0.12));
    }
    // The smock: thatch tapering up its eight sides to a white cap ring, a few windows in white frames.
    add(&mut out.trunk, loft(&[v3(0.0, stage, 0.0), v3(0.0, cap_base, 0.0)], &[v2(4.1, 4.1), v2(2.6, 2.6)], 8));
    add(&mut out.wall, loft(&[v3(0.0, cap_base - 0.1, 0.0), v3(0.0, cap_base + 0.35, 0.0)], &[v2(2.9, 2.9), v2(2.9, 2.9)], 16));
    for (y, angle) in [(10.0f32, 0.4f32), (14.5, 2.6), (12.0, 4.4)] {
        let r = 4.1 - (y - stage) / (cap_base - stage) * 1.5 + 0.05;
        let normal = v3(sinf(angle), 0.0, cosf(angle));
        add(&mut out.wall, transformed(&WorldMesh::cuboid(V3::ZERO, v3(0.9, 1.1, 0.16), V2::ZERO), facing(normal), normal * r + v3(0.0, y, 0.0)));
    }
    // The cap: boat-shaped along the windshaft, its back over the tail.
    let c = cap_base + 0.3;
    add(
        &mut out.trunk,
        loft(
            &[v3(0.0, c, 2.9), v3(0.0, c, 1.2), v3(0.0, c, -1.4), v3(0.0, c, -3.0)],
            &[v2(1.3, 1.1), v2(2.7, 2.3), v2(2.8, 2.4), v2(1.9, 1.7)],
            12,
        ),
    );
    let hub = windmill_hub();
    add(&mut out.iron, WorldMesh::tube(v3(0.0, cap_base + 0.9, -2.4), hub, 0.42, 10));
    add(&mut out.iron, loft(&[hub + v3(0.0, 0.0, 0.35), hub - v3(0.0, 0.0, 0.35)], &[v2(0.75, 0.75), v2(0.75, 0.75)], 10));
    // The tail pole from the cap's back down to the stage, with its winch wheel, to turn the sails into the wind.
    let foot = v3(0.0, stage + 1.4, 7.4);
    add(&mut out.trunk, beam(v3(0.0, cap_base + 0.4, 2.6), foot, 0.36));
    add(&mut out.trunk, beam(v3(-1.6, cap_base - 0.4, 1.8), foot + v3(0.0, 3.5, -1.2), 0.18));
    add(&mut out.trunk, beam(v3(1.6, cap_base - 0.4, 1.8), foot + v3(0.0, 3.5, -1.2), 0.18));
    add(&mut out.trunk, loft(&[foot + v3(-0.08, 0.0, 0.0), foot + v3(0.08, 0.0, 0.0)], &[v2(1.1, 1.1), v2(1.1, 1.1)], 12));
    out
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

/// Turns a box's +z face to look along `normal` (horizontal).
pub fn facing(normal: V3) -> M4 {
    M4::from_quat(Quat::angle_axis(normal.x.atan2(normal.z), v3(0.0, 1.0, 0.0)))
}
