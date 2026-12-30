//! The climbs' kilometre stones, hairpin plates and the glyphs their numbers are set in, faces looking down -x (app
//! `ClimbSignModels.swift`). Where the glyphs go on a sign is placement's (`place::climb_signs`).

use super::segments::{bars, segments_lit};
use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{v2, v3, M4, Quat, V2, V4};

crate::models!(
    /// Glyphs 0 to 9 then "%", 1 m tall, just off the face at x = 0 and read from -x.
    digits,
    (0..=10).map(glyph).collect()
);

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

fn glyph(index: usize) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    if index >= 10 {
        // Two rings and the stroke between them.
        add(&mut out.iron, WorldMesh::cuboid(v3(-0.015, 0.3, -0.16), v3(0.03, 0.22, 0.2), V2::ZERO));
        add(&mut out.iron, WorldMesh::cuboid(v3(-0.015, -0.3, 0.16), v3(0.03, 0.22, 0.2), V2::ZERO));
        let mut stroke = M4::from_quat(Quat::angle_axis(-0.62, v3(1.0, 0.0, 0.0)));
        stroke.cols[3] = V4::new(-0.015, 0.0, 0.0, 1.0);
        out.iron.append(&WorldMesh::cuboid(v3(0.0, 0.0, 0.0), v3(0.03, 1.0, 0.1), V2::ZERO), &stroke);
        return out;
    }
    let (w, h, t) = (0.5f32, 0.5f32, 0.12f32);
    let bars = bars(w, h);
    for &bar in segments_lit(b'0' + index as u8) {
        let flat = [0, 3, 6].contains(&bar);
        let size = if flat { v3(0.03, t, w + t) } else { v3(0.03, h + t, t) };
        add(&mut out.iron, WorldMesh::cuboid(v3(-0.015, bars[bar].x, bars[bar].y), size, V2::ZERO));
    }
    out
}

crate::model!(
    /// A kilometre stone: 1.3 m of white slab on a stone plinth, a red cap rounded over its top.
    kilometre_stone,
    {
        let mut out = SceneryMeshes::default();
        add(&mut out.rock, WorldMesh::cuboid(v3(0.0, -0.15, 0.0), v3(0.42, 0.5, 0.86), V2::ZERO));
        add(&mut out.paint, WorldMesh::cuboid(v3(0.0, 0.65, 0.0), v3(0.28, 1.3, 0.7), V2::ZERO));
        add(
            &mut out.climb_paint,
            WorldMesh::loft(&[v3(-0.15, 1.3, 0.0), v3(0.15, 1.3, 0.0)], &[v2(0.35, 0.35), v2(0.35, 0.35)], 16, v3(0.0, 1.0, 0.0), V2::ZERO),
        );
        add(&mut out.climb_paint, WorldMesh::cuboid(v3(0.0, 1.22, 0.0), v3(0.3, 0.16, 0.71), V2::ZERO));
        // A dark rule between the kilometres and the gradient.
        add(&mut out.iron, WorldMesh::cuboid(v3(-0.145, 0.72, 0.0), v3(0.01, 0.025, 0.5), V2::ZERO));
        out
    }
);

crate::model!(
    /// A hairpin plate on two posts: white inside a red border, big enough to read from the chase camera.
    hairpin_plate,
    {
        let mut out = SceneryMeshes::default();
        let (width, height, y, band) = (1.7f32, 1.3f32, 2.1f32, 0.11f32);
        for z in [-width * 0.38, width * 0.38] {
            add(&mut out.iron, WorldMesh::tube(v3(0.04, -0.3, z), v3(0.04, y + height / 2.0 + 0.05, z), 0.05, 6));
        }
        add(&mut out.paint, WorldMesh::cuboid(v3(0.0, y, 0.0), v3(0.04, height, width), V2::ZERO));
        for dy in [-1.0f32, 1.0] {
            add(&mut out.climb_paint, WorldMesh::cuboid(v3(-0.005, y + dy * (height - band) / 2.0, 0.0), v3(0.05, band, width), V2::ZERO));
        }
        for dz in [-1.0f32, 1.0] {
            add(&mut out.climb_paint, WorldMesh::cuboid(v3(-0.005, y, dz * (width - band) / 2.0), v3(0.05, height, band), V2::ZERO));
        }
        out
    }
);
