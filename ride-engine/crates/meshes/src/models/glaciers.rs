//! The Stelvio's seracs, a metre across and placed scaled up: leaning blocks of ice broken at their tops (app
//! `ClimbGlaciers.swift`).

use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{v2, v3, M4, V2};

crate::models!(seracs, vec![serac(0.15, 1.4), serac(-0.25, 1.0), serac(0.3, 0.7)]);

fn serac(lean: f32, tall: f32) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let up = v3(0.0, 1.0, 0.0);
    let a = WorldMesh::loft(&[v3(0.0, 0.0, 0.0), v3(lean, tall, lean * 0.5)], &[v2(0.6, 0.45), v2(0.38, 0.3)], 5, up, V2::ZERO);
    out.paint.append(&a, &M4::IDENTITY);
    let b = WorldMesh::loft(&[v3(0.35, 0.0, 0.3), v3(0.35 - lean, tall * 0.6, 0.4)], &[v2(0.35, 0.3), v2(0.22, 0.2)], 4, up, V2::ZERO);
    out.paint.append(&b, &M4::IDENTITY);
    out
}
