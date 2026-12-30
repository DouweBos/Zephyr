//! The climbs' one-offs: a café terrace, a pass sign and ploughed snow walls; the alpine chapel and the summit's
//! weather station are modelled files. Fronts face -x unless noted (app `ClimbFeatureModels.swift`).

use crate::mesh::WorldMesh;
use crate::models::modelled;
use crate::num::stride_to_f32;
use crate::scenery::SceneryMeshes;
use crate::simd::{PI, cosf, normalize, sinf, v2, v3, M4, V2, V3};

crate::models!(
    /// The chapel is modelled (alpine_chapel).
    climb_features,
    vec![modelled().clone(), cafe_terrace(), pass_sign()]
);
crate::models!(
    /// The Stelvio's ploughed snow wall, one run of it.
    snow_banks,
    vec![snow_wall()]
);

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

fn cuboid(center: V3, size: V3) -> WorldMesh {
    WorldMesh::cuboid(center, size, V2::ZERO)
}

fn loft(path: &[V3], radii: &[V2], sides: usize) -> WorldMesh {
    WorldMesh::loft(path, radii, sides, v3(0.0, 1.0, 0.0), V2::ZERO)
}

/// Four tables with their chairs under red and white parasols, on a paved deck, along x.
fn cafe_terrace() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.rock, cuboid(v3(0.0, -0.2, 0.0), v3(12.0, 0.5, 4.5)));
    for k in 0..4 {
        let c = v3(k as f32 * 3.0 - 4.5, 0.0, 0.0);
        add(&mut out.iron, WorldMesh::tube(c, c + v3(0.0, 0.74, 0.0), 0.04, 6));
        add(&mut out.paint, loft(&[c + v3(0.0, 0.74, 0.0), c + v3(0.0, 0.77, 0.0)], &[v2(0.4, 0.4), v2(0.4, 0.4)], 12));
        for a in stride_to_f32(0.4, 2.0 * PI, PI / 2.0) {
            let p = c + v3(cosf(a) * 0.75, 0.0, sinf(a) * 0.75);
            add(&mut out.iron, cuboid(p + v3(0.0, 0.23, 0.0), v3(0.42, 0.46, 0.42)));
            let back = v3(0.06, 0.5, 0.06) + v3(sinf(a), 0.0, cosf(a)).abs() * 0.36;
            add(&mut out.iron, cuboid(p + v3(cosf(a) * 0.19, 0.7, sinf(a) * 0.19), back));
        }
        add(&mut out.iron, WorldMesh::tube(c + v3(0.0, 0.77, 0.0), c + v3(0.0, 2.5, 0.0), 0.03, 6));
        let shade = loft(&[c + v3(0.0, 2.1, 0.0), c + v3(0.0, 2.55, 0.0)], &[v2(1.35, 1.35), v2(0.05, 0.05)], 8);
        if k % 2 == 0 {
            add(&mut out.climb_paint, shade);
        } else {
            add(&mut out.paint, shade);
        }
    }
    out
}

/// A white panel on two posts, red-bordered, a white peak on a red disc beside the altitude (placed as glyphs).
fn pass_sign() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    for z in [-1.35f32, 1.35] {
        add(&mut out.iron, WorldMesh::tube(v3(0.06, -0.3, z), v3(0.06, 3.4, z), 0.06, 6));
    }
    add(&mut out.paint, cuboid(v3(0.0, 2.5, 0.0), v3(0.05, 1.5, 3.2)));
    let bands = [
        (3.22f32, 0.0f32, v3(0.06, 0.08, 3.2)),
        (1.78, 0.0, v3(0.06, 0.08, 3.2)),
        (2.5, -1.57, v3(0.06, 1.5, 0.08)),
        (2.5, 1.57, v3(0.06, 1.5, 0.08)),
    ];
    for (y, z, size) in bands {
        add(&mut out.climb_paint, cuboid(v3(-0.005, y, z), size));
    }
    add(&mut out.climb_paint, loft(&[v3(-0.03, 2.5, -1.0), v3(-0.05, 2.5, -1.0)], &[v2(0.42, 0.42), v2(0.42, 0.42)], 18));
    let mut peak = WorldMesh::default();
    let n = v3(-1.0, 0.0, 0.0);
    let ids: Vec<u32> =
        [v3(-0.06, 2.24, -1.32), v3(-0.06, 2.24, -0.68), v3(-0.06, 2.72, -0.98)].iter().map(|&p| peak.vertex0(p, n)).collect();
    peak.triangle(ids[0], ids[2], ids[1]);
    add(&mut out.paint, peak);
    out
}

/// A 4 m run of ploughed snow wall a metre high (placed stretched to its height): a sheer cut face toward the road at
/// -z, a rounded crest and its back running 4.6 m down into the snowfield.
fn snow_wall() -> SceneryMeshes {
    let profile: [V2; 11] = [
        v2(0.0, -0.4), v2(0.0, 0.8), v2(0.06, 0.9), v2(0.2, 0.97), v2(0.45, 1.0), v2(0.8, 0.97), v2(1.3, 0.86),
        v2(2.0, 0.64), v2(2.9, 0.36), v2(3.8, 0.08), v2(4.6, -0.4),
    ]; // (z, y)
    let half = 2.0f32;
    let mut wall = WorldMesh::default();
    let normal = |a: V2, b: V2| normalize(v3(0.0, b.x - a.x, a.y - b.y));
    // The cut face flat, its edge crisp; the crest and back smooth, one normal per profile point.
    let crest = &profile[1..];
    let last = crest.len() - 1;
    let normals: Vec<V3> = (0..crest.len())
        .map(|k| {
            normalize(
                normal(crest[k.saturating_sub(1)], crest[k.max(1)]) + normal(crest[k.min(last - 1)], crest[(k + 1).min(last)]),
            )
        })
        .collect();
    let face: Vec<u32> = [v3(-half, profile[0].y, 0.0), v3(-half, profile[1].y, 0.0), v3(half, profile[1].y, 0.0), v3(half, profile[0].y, 0.0)]
        .iter()
        .map(|&p| wall.vertex0(p, v3(0.0, 0.0, -1.0)))
        .collect();
    wall.triangle(face[0], face[1], face[2]);
    wall.triangle(face[0], face[2], face[3]);
    let left: Vec<u32> = (0..crest.len()).map(|k| wall.vertex0(v3(-half, crest[k].y, crest[k].x), normals[k])).collect();
    let right: Vec<u32> = (0..crest.len()).map(|k| wall.vertex0(v3(half, crest[k].y, crest[k].x), normals[k])).collect();
    for k in 0..crest.len() - 1 {
        wall.triangle(left[k], left[k + 1], right[k + 1]);
        wall.triangle(left[k], right[k + 1], right[k]);
    }
    for end in [-1.0f32, 1.0] {
        let ids: Vec<u32> = profile.iter().map(|p| wall.vertex0(v3(end * half, p.y, p.x), v3(end, 0.0, 0.0))).collect();
        for k in 1..ids.len() - 1 {
            if end > 0.0 {
                wall.triangle(ids[0], ids[k], ids[k + 1]);
            } else {
                wall.triangle(ids[0], ids[k + 1], ids[k]);
            }
        }
    }
    let mut out = SceneryMeshes::default();
    add(&mut out.paint, wall);
    out
}
