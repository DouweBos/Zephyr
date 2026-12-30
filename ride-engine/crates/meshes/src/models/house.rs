//! Village houses: plastered walls on a stone plinth, gables, a tiled roof with depth at its eaves, framed windows
//! with sills and shutters, doors and a chimney (app `HouseModel.swift`). Along x (width) and z (the ridge).

use crate::mesh::WorldMesh;
use crate::scenery::SceneryMeshes;
use crate::simd::{cross, dot, length2, normalize, v2, v3, V2, V3, M4};

/// What the walls are: plaster takes the wall's paint, stone the rock, brick the roof's clay.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Front {
    Plaster,
    Brick,
    Stone,
}

#[derive(Clone, Copy, Debug)]
pub struct HouseStyle {
    pub width: f32,
    pub length: f32,
    pub height: f32,
    pub pitch: f32,
    pub shutters: bool,
    pub finish: Front,
}

impl HouseStyle {
    pub const fn new(width: f32, length: f32, height: f32) -> Self {
        Self { width, length, height, pitch: 0.45, shutters: false, finish: Front::Plaster }
    }
}

pub fn house(style: &HouseStyle) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (w, l, h) = (style.width, style.length, style.height);
    let rise = w * style.pitch;
    let mut walls = WorldMesh::default();
    let id = M4::IDENTITY;
    walls.append(&WorldMesh::cuboid(v3(0.0, h / 2.0 - 0.5, 0.0), v3(w, h + 1.0, l), V2::ZERO), &id);
    out.rock.append(&WorldMesh::cuboid(v3(0.0, -0.3, 0.0), v3(w + 0.08, 1.4, l + 0.08), V2::ZERO), &id);
    out.roof.append(&tiled_roof(v3(0.0, h, 0.0), w, l, rise, 0.16), &id);
    for end in [-1.0f32, 1.0] {
        walls.append(&gable(end * l / 2.0, w, h, rise - 0.14), &id);
    }
    // A chimney through the ridge's lee side, capped.
    walls.append(&WorldMesh::cuboid(v3(w * 0.2, h + rise * 0.9, l * 0.28), v3(0.75, rise * 1.1, 0.75), V2::ZERO), &id);
    match style.finish {
        Front::Plaster => out.wall.append(&walls, &id),
        Front::Stone => out.rock.append(&walls, &id),
        Front::Brick => out.roof.append(&walls, &id),
    }
    out.iron.append(&WorldMesh::cuboid(v3(w * 0.2, h + rise * 1.46, l * 0.28), v3(0.9, 0.08, 0.9), V2::ZERO), &id);

    let rows: &[f32] = if h > 7.2 { &[1.55, 4.15, 6.75] } else if h > 4.6 { &[1.55, 4.15] } else { &[1.55] };
    for side in [-1.0f32, 1.0] {
        // Long sides: windows in bays, a door in the middle bay below.
        let face = Facade { origin: v3(side * w / 2.0, 0.0, 0.0), normal: v3(side, 0.0, 0.0), right: v3(0.0, 0.0, -side) };
        let bays = 2i64.max(((l - 1.2) / 2.3) as i64);
        for bay in 0..bays {
            let along = (bay as f32 + 0.5) / bays as f32 * l - l / 2.0;
            for (row, &y) in rows.iter().enumerate() {
                if row == 0 && bay == bays / 2 {
                    door(&mut out, &face, along);
                } else {
                    window(&mut out, &face, along, y, v2(1.05, if row == 0 { 1.35 } else { 1.15 }), style.shutters);
                }
            }
        }
        // Gable ends: a window each side of the middle below, one small one up in the gable.
        let end = Facade { origin: v3(0.0, 0.0, side * l / 2.0), normal: v3(0.0, 0.0, side), right: v3(side, 0.0, 0.0) };
        for (row, &y) in rows.iter().enumerate() {
            for along in [-w * 0.24, w * 0.24] {
                window(&mut out, &end, along, y, v2(0.95, if row == 0 { 1.3 } else { 1.1 }), style.shutters);
            }
        }
        window(&mut out, &end, 0.0, h + rise * 0.38, v2(0.7, 0.8), false);
    }
    out
}

/// A wall's outside: where it is, which way it faces and which way is right as you look at it.
#[derive(Clone, Copy, Debug)]
pub struct Facade {
    pub origin: V3,
    pub normal: V3,
    pub right: V3,
}

impl Facade {
    pub fn point(&self, along: f32, y: f32, out: f32) -> V3 {
        self.origin + self.right * along + v3(0.0, y, 0.0) + self.normal * out
    }

    /// An axis-aligned box `wide` along the wall, `tall`, standing `deep` off it.
    pub fn cuboid(&self, along: f32, y: f32, wide: f32, tall: f32, deep: f32, out: f32) -> WorldMesh {
        WorldMesh::cuboid(self.point(along, y, out), self.right.abs() * wide + v3(0.0, tall, 0.0) + self.normal.abs() * deep, V2::ZERO)
    }
}

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

pub fn window(out: &mut SceneryMeshes, face: &Facade, along: f32, y: f32, size: V2, shutters: bool) {
    let (wide, tall, bar) = (size.x, size.y, 0.08f32);
    add(&mut out.glass, face.cuboid(along, y, wide, tall, 0.06, -0.01));
    // Frame and glazing bars stand proud of the glass.
    for s in [-1.0f32, 1.0] {
        add(&mut out.wall, face.cuboid(along + s * (wide + bar) / 2.0, y, bar, tall + bar * 2.0, 0.16, 0.0));
        add(&mut out.wall, face.cuboid(along, y + s * (tall + bar) / 2.0, wide, bar, 0.16, 0.0));
    }
    add(&mut out.wall, face.cuboid(along, y, 0.045, tall, 0.1, 0.0));
    add(&mut out.wall, face.cuboid(along, y + tall * 0.18, wide, 0.045, 0.1, 0.0));
    add(&mut out.rock, face.cuboid(along, y - tall / 2.0 - bar - 0.04, wide + 0.34, 0.08, 0.3, 0.06));
    if shutters {
        for s in [-1.0f32, 1.0] {
            add(&mut out.iron, face.cuboid(along + s * (wide * 0.75 + bar + 0.04), y, wide / 2.0, tall + 0.1, 0.05, 0.03));
        }
    }
}

pub fn door(out: &mut SceneryMeshes, face: &Facade, along: f32) {
    let (wide, tall) = (1.0f32, 2.15f32);
    // Painted the roof's red, as village doors often are.
    add(&mut out.roof, face.cuboid(along, tall / 2.0 + 0.3, wide, tall, 0.08, 0.0));
    // A fanlight over it, a frame round it and a step up to it.
    add(&mut out.glass, face.cuboid(along, tall + 0.55, wide, 0.4, 0.06, -0.01));
    for s in [-1.0f32, 1.0] {
        add(&mut out.wall, face.cuboid(along + s * (wide + 0.1) / 2.0, tall / 2.0 + 0.55, 0.1, tall + 0.7, 0.18, 0.0));
    }
    add(&mut out.wall, face.cuboid(along, tall + 0.8, wide + 0.2, 0.1, 0.18, 0.0));
    add(&mut out.wall, face.cuboid(along, tall + 0.3, wide, 0.07, 0.14, 0.0));
    add(&mut out.rock, face.cuboid(along, 0.15, wide + 0.5, 0.3, 0.9, 0.3));
}

/// The triangle of wall under the roof's end.
fn gable(z: f32, width: f32, base: f32, rise: f32) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let n = v3(0.0, 0.0, if z > 0.0 { 1.0 } else { -1.0 });
    let ids: Vec<u32> =
        [v3(-width / 2.0, base, z), v3(width / 2.0, base, z), v3(0.0, base + rise, z)].iter().map(|&p| mesh.vertex0(p, n)).collect();
    if z > 0.0 {
        mesh.triangle(ids[0], ids[1], ids[2]);
    } else {
        mesh.triangle(ids[0], ids[2], ids[1]);
    }
    mesh
}

/// A pitched roof with thickness: tiled slopes (uv in metres), an underside and the board along each edge. Ridge
/// along z, eaves overhanging.
pub fn tiled_roof(center: V3, width: f32, length: f32, rise: f32, thickness: f32) -> WorldMesh {
    let mut mesh = WorldMesh::default();
    let (w, l) = (width / 2.0 + 0.4, length / 2.0 + 0.4);
    let slope = length2(v2(w, rise + 0.15));
    let (ridge, drop) = (center + v3(0.0, rise, 0.0), v3(0.0, -thickness, 0.0));
    let quad = |mesh: &mut WorldMesh, p: [V3; 4], n: V3, uv: [V2; 4]| {
        let ids: Vec<u32> = (0..4).map(|k| mesh.vertex(p[k], n, uv[k])).collect();
        // Wind each quad to face its normal.
        if dot(cross(p[1] - p[0], p[2] - p[0]), n) > 0.0 {
            mesh.triangle(ids[0], ids[1], ids[2]);
            mesh.triangle(ids[0], ids[2], ids[3]);
        } else {
            mesh.triangle(ids[0], ids[2], ids[1]);
            mesh.triangle(ids[0], ids[3], ids[2]);
        }
    };
    let zero = [V2::ZERO; 4];
    for side in [-1.0f32, 1.0] {
        let (eave_a, eave_b) = (center + v3(side * w, -0.15, -l), center + v3(side * w, -0.15, l));
        let (ridge_a, ridge_b) = (ridge + v3(0.0, 0.0, -l), ridge + v3(0.0, 0.0, l));
        let n = normalize(v3(side * (rise + 0.15), w, 0.0));
        quad(&mut mesh, [eave_a, eave_b, ridge_b, ridge_a], n, [v2(-l, slope), v2(l, slope), v2(l, 0.0), v2(-l, 0.0)]);
        quad(&mut mesh, [eave_a + drop, eave_b + drop, ridge_b + drop, ridge_a + drop], -n, zero);
        quad(&mut mesh, [eave_a, eave_b, eave_b + drop, eave_a + drop], v3(side, 0.0, 0.0), zero);
        for end in [-1.0f32, 1.0] {
            let (a, b) = if end < 0.0 { (eave_a, ridge_a) } else { (eave_b, ridge_b) };
            quad(&mut mesh, [a, b, b + drop, a + drop], v3(0.0, 0.0, end), zero);
        }
    }
    // A ridge cap of half-round tiles.
    let cap = WorldMesh::loft(
        &[ridge + v3(0.0, 0.02, -l), ridge + v3(0.0, 0.02, l)],
        &[v2(0.14, 0.12), v2(0.14, 0.12)],
        6,
        v3(0.0, 1.0, 0.0),
        V2::ZERO,
    );
    mesh.append(&cap, &M4::IDENTITY);
    mesh
}
