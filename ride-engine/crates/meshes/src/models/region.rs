//! The regions' vine rows, tussocks and pools (app `RegionScenery.swift`'s near models).

use crate::mesh::WorldMesh;
use crate::models::leaves::{canopy, lobe};
use crate::scenery::SceneryMeshes;
use crate::simd::{cosf, sinf, v2, v3, M4, V2, V3};

crate::model!(
    /// A 10 m square of vineyard: four rows 2.5 m apart of vines trained on posts and wires.
    vine_block,
    make_vine_block()
);
crate::models!(
    /// A reed clump (variant 0) and a tussock of marram or marsh grass (variant 1).
    tussocks,
    vec![make_tussock(26, 2.1, 1.1), make_tussock(10, 0.8, 0.6)]
);
crate::models!(
    /// Still water lying in the marsh, 3–6 m across: a dark mirror the sky shows in.
    pools,
    [3.0f32, 4.5, 6.0]
        .iter()
        .map(|&r| {
            let mut out = SceneryMeshes::default();
            let water = WorldMesh::ellipsoid(V3::ZERO, v3(r, 0.03, r * 0.65), 3, 14, V2::ZERO, None);
            out.glass.append(&water, &M4::IDENTITY);
            out
        })
        .collect()
);

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

fn loft(path: &[V3], radii: &[V2], sides: usize) -> WorldMesh {
    WorldMesh::loft(path, radii, sides, v3(0.0, 1.0, 0.0), V2::ZERO)
}

/// Rows run along x, 2.5 m apart on the world's 1.25 m offset so blocks join up: posts every 5 m carrying two wires,
/// and a vine every 1.25 m, its gnarled stem bare under a leafy head.
fn make_vine_block() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    for row in 0..4i64 {
        let z = row as f32 * 2.5 - 3.75;
        for post in [-2.5f32, 2.5] {
            add(&mut out.trunk, WorldMesh::cuboid(v3(post, 0.75, z), v3(0.08, 1.7, 0.08), V2::ZERO));
        }
        for wire in [0.78f32, 1.3] {
            add(&mut out.iron, WorldMesh::cuboid(v3(0.0, wire, z), v3(10.0, 0.012, 0.012), V2::ZERO));
        }
        for vine in 0..8i64 {
            let x = vine as f32 * 1.25 - 4.375;
            let lean = ((vine * 5 + row * 3) % 7) as f32 / 7.0 - 0.5;
            add(
                &mut out.trunk,
                loft(
                    &[v3(x, -0.1, z), v3(x + lean * 0.08, 0.45, z + lean * 0.05), v3(x, 0.78, z)],
                    &[V2::splat(0.045), V2::splat(0.035), V2::splat(0.03)],
                    4,
                ),
            );
            add(&mut out.trunk, loft(&[v3(x - 0.45, 0.8, z), v3(x + 0.45, 0.8, z)], &[V2::splat(0.018), V2::splat(0.018)], 3));
            let head = v3(x + lean * 0.1, 1.12, z);
            let leaves = canopy(
                &[lobe(head, v3(0.48, 0.32, 0.24), 0.6 + lean * 0.4)],
                head - v3(0.0, 0.2, 0.0),
                8.0,
                (0.32, 0.5),
                (row * 8 + vine + 1) as u64,
            );
            add(&mut out.leaves, leaves);
        }
    }
    out
}

fn make_tussock(blades: i64, height: f32, spread: f32) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    for b in 0..blades {
        let a = b as f32 * 2.4;
        let r = spread * (0.3 + 0.7 * ((b * 7) % 5) as f32 / 4.0);
        let foot = v3(cosf(a) * r * 0.3, -0.1, sinf(a) * r * 0.3);
        let tip = v3(cosf(a) * r, height * (0.75 + 0.25 * ((b * 3) % 4) as f32 / 3.0), sinf(a) * r);
        add(
            &mut out.foliage,
            loft(&[foot, (foot + tip) / 2.0 + v3(0.0, 0.1, 0.0), tip], &[v2(0.05, 0.02), v2(0.035, 0.015), V2::splat(0.005)], 3),
        );
    }
    out
}
