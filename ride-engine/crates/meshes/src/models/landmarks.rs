//! The landmarks' models: belfry church, hilltop chapel, beacon tower, fort, col refuge, market hall, the arches over
//! the sprint and the climbs, and the fishing boat. Along x, front (toward the road) at -z (app `LandmarkModels.swift`).

use super::climb_arch::summit_arch;
use super::house::{door, tiled_roof, window, Facade};
use super::windmill::transformed;
use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{PI, cosf, sinf, v2, v3, M4, Quat, V2, V3};

crate::model!(belfry, make_belfry());
crate::model!(chapel, make_chapel());
crate::model!(beacon, make_beacon());
crate::model!(fort, make_fort());
crate::model!(refuge, make_refuge());
crate::model!(market_hall, make_market_hall());
crate::models!(
    /// Over a main road and over a lane.
    sprint_banners,
    vec![banner(4.6), banner(3.0)]
);
crate::models!(climb_banners, vec![summit_arch(4.6), summit_arch(3.0)]);
crate::model!(boat, make_boat());

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

fn cuboid(center: V3, size: V3) -> WorldMesh {
    WorldMesh::cuboid(center, size, V2::ZERO)
}

fn loft(path: &[V3], radii: &[V2], sides: usize) -> WorldMesh {
    WorldMesh::loft(path, radii, sides, v3(0.0, 1.0, 0.0), V2::ZERO)
}

fn turn_y(angle: f32) -> M4 {
    M4::from_quat(Quat::angle_axis(angle, v3(0.0, 1.0, 0.0)))
}

/// A pitched roof with its ridge along x.
pub fn roof_along_x(center: V3, width: f32, length: f32, rise: f32) -> WorldMesh {
    transformed(&tiled_roof(V3::ZERO, width, length, rise, 0.16), turn_y(PI / 2.0), center)
}

/// A square pyramid, `base` wide, from `y` up to `y + height`.
pub fn pyramid(center: V3, base: f32, height: f32) -> WorldMesh {
    let shape = loft(&[V3::ZERO, v3(0.0, height, 0.0)], &[V2::splat(base * 0.707), v2(0.04, 0.04)], 4);
    transformed(&shape, turn_y(PI / 4.0), center)
}

/// A row of merlons round a rectangle's top, `size` wide in x and z, at `y`.
fn battlements(out: &mut SceneryMeshes, center: V3, size: V2, y: f32) {
    for along_x in [true, false] {
        let (along, across) = if along_x { (size.x, size.y) } else { (size.y, size.x) };
        let count = (along / 1.6) as i64;
        for k in 0..count {
            let t = (k as f32 + 0.5) / count as f32 * along - along / 2.0;
            for side in [-1.0f32, 1.0] {
                let p = if along_x { v3(t, y, side * across / 2.0) } else { v3(side * across / 2.0, y, t) };
                add(&mut out.rock, cuboid(center + p, v3(0.8, 0.9, 0.8)));
            }
        }
    }
}

/// The triangle of wall under an x-ridged roof's end at `x`, from `base` to `top`, `half` either side.
fn gable_x(x: f32, end: f32, base: f32, top: f32, half: f32) -> WorldMesh {
    let mut gable = WorldMesh::default();
    let n = v3(end, 0.0, 0.0);
    let ids: Vec<u32> = [v3(x, base, -half), v3(x, base, half), v3(x, top, 0.0)].iter().map(|&p| gable.vertex0(p, n)).collect();
    if end > 0.0 {
        gable.triangle(ids[0], ids[2], ids[1]);
    } else {
        gable.triangle(ids[0], ids[1], ids[2]);
    }
    gable
}

fn make_belfry() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    // The nave, 22 by 10 m, its tower at the +x end.
    add(&mut out.wall, cuboid(v3(0.0, 3.75, 0.0), v3(22.0, 9.5, 10.0)));
    add(&mut out.rock, cuboid(v3(0.0, -0.4, 0.0), v3(22.3, 1.8, 10.3)));
    add(&mut out.roof, roof_along_x(v3(0.0, 8.5, 0.0), 10.0, 22.0, 5.0));
    for end in [-1.0f32, 1.0] {
        add(&mut out.wall, gable_x(end * 11.0, end, 8.5, 13.4, 5.0));
    }
    for side in [-1.0f32, 1.0] {
        let face = Facade { origin: v3(0.0, 0.0, side * 5.0), normal: v3(0.0, 0.0, side), right: v3(side, 0.0, 0.0) };
        for k in 0..5 {
            let along = (k as f32 - 2.0) * 3.8;
            add(&mut out.glass, face.cuboid(along, 4.6, 1.3, 3.8, 0.06, -0.01));
            add(&mut out.rock, face.cuboid(along, 6.65, 1.7, 0.35, 0.25, 0.04));
            add(&mut out.rock, face.cuboid(along, 2.55, 1.7, 0.25, 0.3, 0.06));
        }
        // Buttresses between the windows.
        for k in 0..6 {
            add(&mut out.rock, face.cuboid((k as f32 - 2.5) * 3.8, 2.6, 0.7, 5.6, 0.9, 0.4));
        }
    }
    // A round apse at the -x end.
    add(&mut out.wall, loft(&[v3(-11.0, -0.5, 0.0), v3(-11.0, 7.0, 0.0)], &[v2(4.2, 4.2), v2(4.2, 4.2)], 14));
    add(&mut out.roof, loft(&[v3(-11.0, 7.0, 0.0), v3(-11.0, 10.5, 0.0)], &[v2(4.6, 4.6), v2(0.1, 0.1)], 14));
    // The tower: stone, a cornice, a belfry stage of open arches, a lead spire.
    let tower = v3(13.5, 0.0, 0.0);
    add(&mut out.rock, cuboid(tower + v3(0.0, 10.75, 0.0), v3(6.0, 23.5, 6.0)));
    add(&mut out.rock, cuboid(tower + v3(0.0, 22.7, 0.0), v3(6.8, 0.6, 6.8)));
    let faces = [
        (v3(1.0, 0.0, 0.0), v3(0.0, 0.0, -1.0)),
        (v3(-1.0, 0.0, 0.0), v3(0.0, 0.0, 1.0)),
        (v3(0.0, 0.0, 1.0), v3(1.0, 0.0, 0.0)),
        (v3(0.0, 0.0, -1.0), v3(-1.0, 0.0, 0.0)),
    ];
    for (normal, right) in faces {
        let face = Facade { origin: tower + normal * 3.0, normal, right };
        for along in [-1.2f32, 1.2] {
            add(&mut out.iron, face.cuboid(along, 19.4, 1.1, 3.2, 0.1, 0.01));
        }
        add(&mut out.wall, face.cuboid(0.0, 15.2, 2.0, 2.0, 0.1, 0.02));
        add(&mut out.iron, face.cuboid(0.0, 15.5, 0.08, 0.8, 0.05, 0.08));
        add(&mut out.glass, face.cuboid(0.0, 9.5, 0.7, 2.2, 0.06, 0.01));
    }
    add(&mut out.iron, pyramid(tower + v3(0.0, 23.0, 0.0), 6.4, 11.0));
    add(&mut out.iron, WorldMesh::tube(tower + v3(0.0, 33.8, 0.0), tower + v3(0.0, 36.0, 0.0), 0.06, 6));
    add(&mut out.iron, cuboid(tower + v3(0.0, 35.2, 0.0), v3(0.9, 0.08, 0.08)));
    let front = Facade { origin: tower + v3(0.0, 0.0, -3.0), normal: v3(0.0, 0.0, -1.0), right: v3(-1.0, 0.0, 0.0) };
    door(&mut out, &front, 0.0);
    out
}

fn make_chapel() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.wall, cuboid(v3(0.0, 2.0, 0.0), v3(11.0, 5.0, 6.5)));
    add(&mut out.rock, cuboid(v3(0.0, -0.6, 0.0), v3(11.3, 2.2, 6.8)));
    add(&mut out.roof, roof_along_x(v3(0.0, 4.5, 0.0), 6.5, 11.0, 3.2));
    for end in [-1.0f32, 1.0] {
        add(&mut out.wall, gable_x(end * 5.5, end, 4.5, 7.6, 3.25));
    }
    for side in [-1.0f32, 1.0] {
        let face = Facade { origin: v3(0.0, 0.0, side * 3.25), normal: v3(0.0, 0.0, side), right: v3(side, 0.0, 0.0) };
        for along in [-3.0f32, 3.0] {
            add(&mut out.glass, face.cuboid(along, 2.4, 0.8, 2.0, 0.06, -0.01));
        }
    }
    // A bell-cote on the +x gable: two piers, an arch, a bell, a little roof.
    for z in [-0.7f32, 0.7] {
        add(&mut out.rock, cuboid(v3(5.3, 8.4, z), v3(0.5, 1.8, 0.4)));
    }
    add(&mut out.rock, cuboid(v3(5.3, 9.45, 0.0), v3(0.5, 0.35, 1.9)));
    add(&mut out.iron, loft(&[v3(5.3, 9.2, 0.0), v3(5.3, 8.4, 0.0)], &[v2(0.12, 0.12), v2(0.36, 0.36)], 10));
    add(&mut out.roof, roof_along_x(v3(5.3, 9.65, 0.0), 2.0, 0.9, 0.6));
    add(&mut out.iron, WorldMesh::tube(v3(-5.5, 7.6, 0.0), v3(-5.5, 9.0, 0.0), 0.06, 6));
    add(&mut out.iron, cuboid(v3(-5.5, 8.6, 0.0), v3(0.08, 0.08, 0.7)));
    let front = Facade { origin: v3(-5.5, 0.0, 0.0), normal: v3(-1.0, 0.0, 0.0), right: v3(0.0, 0.0, 1.0) };
    door(&mut out, &front, 0.0);
    out
}

fn make_beacon() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(
        &mut out.rock,
        loft(&[v3(0.0, -2.0, 0.0), v3(0.0, 1.0, 0.0), v3(0.0, 12.4, 0.0)], &[v2(3.6, 3.6), v2(3.3, 3.3), v2(2.8, 2.8)], 18),
    );
    add(&mut out.rock, loft(&[v3(0.0, 12.4, 0.0), v3(0.0, 13.2, 0.0)], &[v2(3.2, 3.2), v2(3.2, 3.2)], 18));
    for k in 0..10 {
        let a = k as f32 / 10.0 * 2.0 * PI;
        add(&mut out.rock, cuboid(v3(cosf(a) * 2.9, 13.7, sinf(a) * 2.9), v3(0.9, 1.0, 0.9)));
    }
    // The brazier on its iron post.
    add(&mut out.iron, WorldMesh::tube(v3(0.0, 13.2, 0.0), v3(0.0, 15.5, 0.0), 0.14, 8));
    add(&mut out.iron, loft(&[v3(0.0, 15.3, 0.0), v3(0.0, 16.3, 0.0)], &[v2(0.3, 0.3), v2(0.9, 0.9)], 12));
    for y in [3.5f32, 7.5] {
        let a = y * 0.7;
        add(&mut out.glass, cuboid(v3(cosf(a) * 3.05, y, sinf(a) * 3.05), v3(0.35, 1.3, 0.35)));
    }
    let front = Facade { origin: v3(0.0, 0.0, -3.25), normal: v3(0.0, 0.0, -1.0), right: v3(-1.0, 0.0, 0.0) };
    door(&mut out, &front, 0.0);
    out
}

fn make_fort() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (half, height) = (18.0f32, 7.0f32);
    // Curtain walls, a little battered, round a square court.
    let walls = [
        (v3(0.0, 0.0, -half), v3(half * 2.0, 1.0, 3.0)),
        (v3(0.0, 0.0, half), v3(half * 2.0, 1.0, 3.0)),
        (v3(-half, 0.0, 0.0), v3(3.0, 1.0, half * 2.0)),
        (v3(half, 0.0, 0.0), v3(3.0, 1.0, half * 2.0)),
    ];
    for (center, size) in walls {
        add(&mut out.rock, cuboid(center + v3(0.0, height / 2.0 - 2.0, 0.0), v3(size.x, height + 4.0, size.z)));
        add(&mut out.rock, cuboid(center + v3(0.0, -1.5, 0.0), v3(size.x + 1.2, 3.0, size.z + 1.2)));
    }
    battlements(&mut out, v3(0.0, height + 0.45, 0.0), v2(half * 2.0 + 3.0, half * 2.0 + 3.0), 0.0);
    // Round towers at the corners, higher than the walls, each with its battlements.
    for cx in [-1.0f32, 1.0] {
        for cz in [-1.0f32, 1.0] {
            let c = v3(cx * half, 0.0, cz * half);
            add(&mut out.rock, loft(&[c + v3(0.0, -3.0, 0.0), c + v3(0.0, height + 2.5, 0.0)], &[v2(5.0, 5.0), v2(4.4, 4.4)], 16));
            for k in 0..9 {
                let a = k as f32 / 9.0 * 2.0 * PI;
                add(&mut out.rock, cuboid(c + v3(cosf(a) * 4.1, height + 3.0, sinf(a) * 4.1), v3(0.9, 1.0, 0.9)));
            }
            add(
                &mut out.roof,
                loft(&[c + v3(0.0, height + 2.5, 0.0), c + v3(0.0, height + 6.5, 0.0)], &[v2(3.6, 3.6), v2(0.1, 0.1)], 16),
            );
        }
    }
    // The gatehouse in the front wall, its arch dark, a flagpole over it.
    add(&mut out.rock, cuboid(v3(0.0, height / 2.0 + 0.5, -half), v3(8.0, height + 3.0, 5.0)));
    battlements(&mut out, v3(0.0, height + 4.45, -half), v2(8.0, 5.0), 0.0);
    add(&mut out.iron, cuboid(v3(0.0, 2.2, -half - 2.52), v3(3.2, 4.4, 0.1)));
    add(&mut out.iron, WorldMesh::tube(v3(0.0, height + 4.0, -half), v3(0.0, height + 12.0, -half), 0.08, 6));
    add(&mut out.roof, cuboid(v3(1.1, height + 11.0, -half), v3(2.2, 1.3, 0.05)));
    // The keep in the court.
    add(&mut out.rock, cuboid(v3(4.0, 4.0, 4.0), v3(12.0, 12.0, 10.0)));
    add(&mut out.roof, tiled_roof(v3(4.0, 10.0, 4.0), 12.0, 10.0, 3.5, 0.16));
    out
}

fn make_refuge() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    add(&mut out.rock, cuboid(v3(0.0, 1.1, 0.0), v3(10.0, 4.2, 7.0)));
    add(&mut out.roof, roof_along_x(v3(0.0, 3.2, 0.0), 7.0, 10.0, 3.4));
    for end in [-1.0f32, 1.0] {
        add(&mut out.trunk, gable_x(end * 5.0, end, 3.2, 6.5, 3.5));
    }
    let front = Facade { origin: v3(0.0, 0.0, -3.5), normal: v3(0.0, 0.0, -1.0), right: v3(-1.0, 0.0, 0.0) };
    door(&mut out, &front, 1.5);
    for along in [-2.5f32, 3.8] {
        window(&mut out, &front, along, 1.6, v2(0.8, 0.9), true);
    }
    add(&mut out.rock, cuboid(v3(-3.0, 5.6, 1.4), v3(0.8, 3.0, 0.8)));
    // A bench by the door.
    add(&mut out.trunk, cuboid(v3(-1.0, 0.45, -4.1), v3(2.4, 0.1, 0.45)));
    out
}

fn make_market_hall() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (length, width) = (18.0f32, 9.0f32);
    add(&mut out.rock, cuboid(v3(0.0, -0.5, 0.0), v3(length + 0.6, 1.4, width + 0.6)));
    // Stone pillars round the edge, open between, under a heavy roof.
    for i in 0..=6 {
        for z in [-width / 2.0 + 0.4, width / 2.0 - 0.4] {
            let nudge = if i == 0 { 0.4 } else if i == 6 { -0.4 } else { 0.0 };
            add(&mut out.rock, cuboid(v3(i as f32 * 3.0 - 9.0 + nudge, 1.9, z), v3(0.6, 3.8, 0.6)));
        }
    }
    for x in [-length / 2.0 + 0.4, length / 2.0 - 0.4] {
        add(&mut out.rock, cuboid(v3(x, 1.9, 0.0), v3(0.6, 3.8, 0.6)));
    }
    for z in [-width / 2.0 + 0.4, width / 2.0 - 0.4] {
        add(&mut out.wall, cuboid(v3(0.0, 4.0, z), v3(length, 0.5, 0.5)));
    }
    for x in [-length / 2.0 + 0.4, length / 2.0 - 0.4] {
        add(&mut out.wall, cuboid(v3(x, 4.0, 0.0), v3(0.5, 0.5, width)));
    }
    add(&mut out.roof, roof_along_x(v3(0.0, 4.3, 0.0), width, length, 3.8));
    // Stalls under it: tables with red awnings.
    for x in [-6.0f32, -1.5, 3.0, 7.0] {
        add(&mut out.trunk, cuboid(v3(x, 0.85, -2.0), v3(2.2, 0.12, 1.0)));
        add(&mut out.roof, cuboid(v3(x, 2.4, -2.3), v3(2.4, 0.06, 1.4)));
    }
    out
}

/// A sprint's arch over the road: posts in the verges either side of a `span` half-width, a green banner across.
pub fn banner(span: f32) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let post = span + 1.3;
    for side in [-1.0f32, 1.0] {
        add(&mut out.iron, WorldMesh::tube(v3(0.0, -0.3, side * post), v3(0.0, 6.4, side * post), 0.16, 8));
        add(&mut out.rock, cuboid(v3(0.0, -0.1, side * post), v3(0.7, 0.5, 0.7)));
    }
    add(&mut out.iron, cuboid(v3(0.0, 6.2, 0.0), v3(0.2, 0.2, post * 2.0 + 0.3)));
    let (board, at) = (v3(0.06, 1.2, post * 2.0 - 0.6), v3(0.0, 5.4, 0.0));
    // Green, banded white top and bottom.
    add(&mut out.sprint_paint, cuboid(at, board));
    for dy in [-0.5f32, 0.5] {
        add(&mut out.paint, cuboid(at + v3(0.0, dy, 0.0), v3(0.08, 0.12, board.z)));
    }
    out
}

fn make_boat() -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    // A red hull, half under the water, a white wheelhouse, a mast and boom.
    add(&mut out.roof, WorldMesh::ellipsoid(v3(0.0, -0.1, 0.0), v3(4.4, 1.2, 1.6), 8, 16, V2::ZERO, None));
    add(&mut out.wall, cuboid(v3(0.2, 0.95, 0.0), v3(7.4, 0.18, 2.6)));
    add(&mut out.wall, cuboid(v3(1.0, 1.95, 0.0), v3(1.9, 1.9, 1.7)));
    add(&mut out.roof, cuboid(v3(1.0, 2.95, 0.0), v3(2.1, 0.12, 1.9)));
    for z in [-0.86f32, 0.86] {
        add(&mut out.glass, cuboid(v3(1.0, 2.3, z), v3(1.4, 0.55, 0.04)));
    }
    add(&mut out.glass, cuboid(v3(1.96, 2.3, 0.0), v3(0.04, 0.55, 1.3)));
    add(&mut out.iron, WorldMesh::tube(v3(-1.2, 1.0, 0.0), v3(-1.2, 7.0, 0.0), 0.07, 6));
    add(&mut out.iron, WorldMesh::tube(v3(-1.2, 2.4, 0.0), v3(-3.9, 1.8, 0.0), 0.05, 6));
    out
}
