//! A climb's arch as a summit finish is dressed: lattice towers in polka-dot wraps, a gantry across with the climber's
//! banner and a red roundel each face. Along x (the way it's ridden), +z to the rider's right (app `ClimbArchModel.swift`).

use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{PI, cosf, cross, length, normalize, sinf, v2, v3, M4, V2, V3};

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

/// Over a road of `span` half-width.
pub fn summit_arch(span: f32) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    // Towers clear of the flags beside the arch (WorldLife.archFlags, from 2.2 m past the road).
    let (post, height, leg) = (span + 1.2, 8.0f32, 0.9f32);
    for side in [-1.0f32, 1.0] {
        let z = side * post;
        add(&mut out.rock, WorldMesh::cuboid(v3(0.0, -0.1, z), v3(1.2, 0.5, 1.2), V2::ZERO));
        lattice(&mut out, v3(0.0, 0.0, z), v3(0.0, height, z), leg);
        // A wrap round the tower's front and back, polka-dotted, its foot clear of the road's spray.
        for face in [-1.0f32, 1.0] {
            let x = face * (leg / 2.0 + 0.04);
            add(&mut out.paint, WorldMesh::cuboid(v3(x, 3.6, z), v3(0.04, 4.8, leg + 0.1), V2::ZERO));
            polka_dots(&mut out.climb_paint, v3(x + face * 0.02, 3.6, z), v2(4.8, leg + 0.1), 0.42, 0.12, 0.0);
        }
    }
    // The gantry: a lattice beam across the towers' tops.
    lattice(&mut out, v3(0.0, height - 0.5, -post), v3(0.0, height - 0.5, post), 1.0);
    let board = v2(2.3, post * 2.0 - leg - 0.2);
    let at = v3(0.0, height - 2.25, 0.0);
    add(&mut out.paint, WorldMesh::cuboid(at, v3(0.08, board.x, board.y), V2::ZERO));
    for dy in [-board.x / 2.0, board.x / 2.0] {
        add(&mut out.climb_paint, WorldMesh::cuboid(at + v3(0.0, dy, 0.0), v3(0.1, 0.16, board.y), V2::ZERO));
    }
    for face in [-1.0f32, 1.0] {
        let x = face * 0.05;
        polka_dots(&mut out.climb_paint, at + v3(x, 0.0, 0.0), v2(board.x - 0.4, board.y), 0.6, 0.15, 1.25);
        // The roundel: a red disc, a white peak on it.
        let roundel = WorldMesh::loft(
            &[at + v3(x, 0.0, 0.0), at + v3(x * 1.3, 0.0, 0.0)],
            &[v2(0.95, 0.95), v2(0.95, 0.95)],
            24,
            v3(0.0, 1.0, 0.0),
            V2::ZERO,
        );
        add(&mut out.climb_paint, roundel);
        add(&mut out.paint, peak(at + v3(x * 1.5, -0.1, 0.0), 1.1, 0.8));
    }
    out
}

/// A square lattice mast from `a` to `b`: four chords and a rung each metre.
fn lattice(out: &mut SceneryMeshes, a: V3, b: V3, width: f32) {
    let along = normalize(b - a);
    let len = length(b - a);
    let side = if along.y.abs() > 0.9 { v3(1.0, 0.0, 0.0) } else { v3(0.0, 1.0, 0.0) };
    let other = cross(along, side);
    let h = width / 2.0;
    let corners = [side * h + other * h, side * h - other * h, -side * h - other * h, -side * h + other * h];
    for c in corners {
        add(&mut out.iron, WorldMesh::tube(a + c, b + c, 0.05, 6));
    }
    for k in 0..=(len as i64) {
        let p = a + along * k as f32;
        for i in 0..4 {
            add(&mut out.iron, WorldMesh::tube(p + corners[i], p + corners[(i + 1) % 4], 0.03, 4));
        }
    }
}

/// Red dots in staggered rows over a face `size` (height, width), facing ±x as `centre.x` lies: flat hexagons, so a
/// summit's arches stay cheap.
fn polka_dots(mesh: &mut WorldMesh, centre: V3, size: V2, pitch: f32, radius: f32, keep_clear: f32) {
    let (rows, columns) = ((size.x / pitch) as i64, (size.y / pitch) as i64);
    for r in 0..rows {
        for c in 0..columns {
            let y = (r as f32 + 0.5) * pitch - rows as f32 * pitch / 2.0;
            let z = (c as f32 + if r % 2 == 0 { 0.5 } else { 1.0 }) * pitch - columns as f32 * pitch / 2.0;
            if !(z.abs() < size.y / 2.0 - radius && (keep_clear == 0.0 || y.hypot(z) > keep_clear)) {
                continue;
            }
            disc(mesh, centre + v3(0.0, y, z), radius, if centre.x < 0.0 { -1.0 } else { 1.0 });
        }
    }
}

fn disc(mesh: &mut WorldMesh, c: V3, radius: f32, facing: f32) {
    let n = v3(facing, 0.0, 0.0);
    let hub = mesh.vertex0(c, n);
    let rim: Vec<u32> = (0..6)
        .map(|k| {
            let a = k as f32 * PI / 3.0;
            mesh.vertex0(c + v3(0.0, cosf(a) * radius, sinf(a) * radius), n)
        })
        .collect();
    for k in 0..6 {
        let (i, j) = (rim[k], rim[(k + 1) % 6]);
        if facing < 0.0 {
            mesh.triangle(hub, j, i);
        } else {
            mesh.triangle(hub, i, j);
        }
    }
}

/// A flat white mountain on the roundel, standing off it toward ±x.
fn peak(base: V3, width: f32, height: f32) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let n = v3(if base.x > 0.0 { 1.0 } else { -1.0 }, 0.0, 0.0);
    let a = mesh.vertex0(base + v3(0.0, -height / 2.0, -width / 2.0), n);
    let b = mesh.vertex0(base + v3(0.0, -height / 2.0, width / 2.0), n);
    let c = mesh.vertex0(base + v3(0.0, height / 2.0, width * 0.08), n);
    let d = mesh.vertex0(base + v3(0.0, height * 0.05, -width * 0.28), n);
    let e = mesh.vertex0(base + v3(0.0, height * 0.12, width * 0.42), n);
    for (i, j, k) in [(a, b, c), (a, c, d), (b, e, c)] {
        if n.x < 0.0 {
            mesh.triangle(i, j, k);
        } else {
            mesh.triangle(i, k, j);
        }
    }
    mesh
}
