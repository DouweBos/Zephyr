//! The climbs' one-offs: an alpine chapel, a café terrace, a pass sign, ploughed snow walls and the summit's weather
//! station. Fronts face -x unless noted (app `ClimbFeatureModels.swift`).

use super::house::{door, Facade};
use super::landmarks::{pyramid, roof_along_x};
use crate::mesh::WorldMesh;
use crate::num::{stride_through_f32, stride_to_f32};
use crate::scenery::SceneryMeshes;
use crate::simd::{PI, cosf, normalize, sinf, v2, v3, M4, V2, V3};

crate::models!(climb_features, vec![alpine_chapel(), cafe_terrace(), pass_sign()]);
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

/// A stone nave along x under a clay roof, a square bell tower at its -x end with a slated spire.
fn alpine_chapel() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.rock, cuboid(v3(1.5, 2.2, 0.0), v3(12.0, 5.4, 7.0)));
    // The terrace it stands on, walled down to the slope below.
    add(&mut out.rock, cuboid(v3(-0.5, -5.6, 0.0), v3(17.0, 11.0, 10.0)));
    add(&mut out.roof, roof_along_x(v3(1.5, 4.9, 0.0), 7.0, 12.0, 3.0));
    for end in [-1.0f32, 1.0] {
        let mut gable = WorldMesh::default();
        let (x, n) = (1.5 + end * 6.0, v3(end, 0.0, 0.0));
        let ids: Vec<u32> = [v3(x, 4.9, -3.5), v3(x, 4.9, 3.5), v3(x, 7.8, 0.0)].iter().map(|&p| gable.vertex0(p, n)).collect();
        if end > 0.0 {
            gable.triangle(ids[0], ids[2], ids[1]);
        } else {
            gable.triangle(ids[0], ids[1], ids[2]);
        }
        add(&mut out.rock, gable);
    }
    for side in [-1.0f32, 1.0] {
        let face = Facade { origin: v3(1.5, 0.0, side * 3.5), normal: v3(0.0, 0.0, side), right: v3(side, 0.0, 0.0) };
        for along in [-3.0f32, 0.5, 4.0] {
            add(&mut out.glass, face.cuboid(along, 3.0, 0.7, 2.2, 0.06, -0.01));
        }
    }
    // The tower: stone shaft, belfry openings, a spire and its cross.
    add(&mut out.rock, cuboid(v3(-5.8, 6.5, 0.0), v3(3.4, 14.0, 3.4)));
    for (n, r) in [(v3(-1.0, 0.0, 0.0), v3(0.0, 0.0, 1.0)), (v3(0.0, 0.0, 1.0), v3(1.0, 0.0, 0.0)), (v3(0.0, 0.0, -1.0), v3(-1.0, 0.0, 0.0))] {
        let face = Facade { origin: v3(-5.8, 0.0, 0.0) + n * 1.7, normal: n, right: r };
        add(&mut out.iron, face.cuboid(0.0, 11.6, 0.9, 1.6, 0.06, 0.0));
    }
    add(&mut out.iron, pyramid(v3(-5.8, 13.5, 0.0), 3.8, 6.5));
    add(&mut out.iron, WorldMesh::tube(v3(-5.8, 19.8, 0.0), v3(-5.8, 21.4, 0.0), 0.06, 6));
    add(&mut out.iron, cuboid(v3(-5.8, 21.0, 0.0), v3(0.08, 0.08, 0.8)));
    let front = Facade { origin: v3(-7.5, 0.0, 0.0), normal: v3(-1.0, 0.0, 0.0), right: v3(0.0, 0.0, 1.0) };
    door(&mut out, &front, 0.0);
    out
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

crate::model!(
    /// The summit's weather station: a block, a white drum tower with a gallery and a lattice mast banded red and white
    /// with dishes on it; its door faces -x.
    summit_tower,
    make_summit_tower()
);

fn make_summit_tower() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.wall, cuboid(v3(4.0, 3.5, 0.0), v3(18.0, 8.0, 13.0)));
    add(&mut out.rock, cuboid(v3(4.0, -0.6, 0.0), v3(18.4, 2.0, 13.4)));
    for side in [-1.0f32, 1.0] {
        let face = Facade { origin: v3(4.0, 0.0, side * 6.5), normal: v3(0.0, 0.0, side), right: v3(side, 0.0, 0.0) };
        for along in stride_through_f32(-7.0, 7.0, 2.8) {
            for y in [1.6f32, 4.8] {
                add(&mut out.glass, face.cuboid(along, y, 1.4, 1.2, 0.06, -0.01));
            }
        }
    }
    add(&mut out.wall, loft(&[v3(-3.0, 7.0, 0.0), v3(-3.0, 26.0, 0.0)], &[v2(4.4, 4.4), v2(3.8, 3.8)], 20));
    add(&mut out.iron, loft(&[v3(-3.0, 26.0, 0.0), v3(-3.0, 26.4, 0.0)], &[v2(5.2, 5.2), v2(5.2, 5.2)], 20));
    add(&mut out.glass, loft(&[v3(-3.0, 26.4, 0.0), v3(-3.0, 28.6, 0.0)], &[v2(3.9, 3.9), v2(3.9, 3.9)], 20));
    add(&mut out.wall, WorldMesh::ellipsoid(v3(-3.0, 29.4, 0.0), v3(4.1, 2.2, 4.1), 6, 18, V2::ZERO, None));
    for band in 0..8 {
        let (y, r) = (31.0 + band as f32 * 2.6, 0.75 - band as f32 * 0.06);
        let piece = loft(&[v3(-3.0, y, 0.0), v3(-3.0, y + 2.6, 0.0)], &[v2(r, r), v2(r - 0.06, r - 0.06)], 8);
        if band % 2 == 0 {
            add(&mut out.climb_paint, piece);
        } else {
            add(&mut out.paint, piece);
        }
    }
    for (y, turn) in [(34.0f32, 0.4f32), (38.5, 2.6)] {
        let c = v3(-3.0 + cosf(turn) * 0.9, y, sinf(turn) * 0.9);
        add(&mut out.paint, WorldMesh::ellipsoid(c, v3(0.9, 0.9, 0.25), 4, 12, V2::ZERO, None));
    }
    add(&mut out.iron, WorldMesh::tube(v3(-3.0, 51.8, 0.0), v3(-3.0, 56.0, 0.0), 0.08, 6));
    out
}
