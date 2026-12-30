//! The classic climbs' buildings: stone houses, chalets, apartment blocks, pass hotels, farmhouses and barns, along x
//! (width) and z (the ridge), front (+x) toward the road (app `ClimbHouseModels.swift`).

use super::house::{door, house, window, Facade, Front, HouseStyle};
use crate::mesh::WorldMesh;
use crate::num::stride_through_f32;
use crate::scenery::SceneryMeshes;
use crate::simd::{v2, v3, M4, V2, V3};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ClimbHouse {
    StoneHouse, TallStoneHouse, PlasterHouse, Chalet, Apartments, PassHotel, Farmhouse, Barn,
}

impl ClimbHouse {
    pub const ALL: [ClimbHouse; 8] = [
        Self::StoneHouse, Self::TallStoneHouse, Self::PlasterHouse, Self::Chalet, Self::Apartments, Self::PassHotel,
        Self::Farmhouse, Self::Barn,
    ];

    /// Half its width across the road, its height to the eaves and half its length along the road, metres.
    pub fn size(self) -> V3 {
        match self {
            Self::StoneHouse => v3(3.5, 6.0, 5.0),
            Self::TallStoneHouse => v3(3.0, 8.6, 6.0),
            Self::PlasterHouse => v3(3.75, 5.8, 4.5),
            Self::Chalet => v3(5.0, 6.0, 6.5),
            Self::Apartments => v3(7.0, 17.0, 16.0),
            Self::PassHotel => v3(6.0, 11.5, 11.0),
            Self::Farmhouse => v3(3.5, 3.2, 9.0),
            Self::Barn => v3(5.0, 4.5, 8.0),
        }
    }

    pub fn pitch(self) -> f32 {
        match self {
            Self::StoneHouse | Self::TallStoneHouse | Self::PlasterHouse => 0.32,
            Self::Chalet => 0.48,
            Self::Apartments => 0.3,
            Self::PassHotel => 0.36,
            Self::Farmhouse => 0.85,
            Self::Barn => 0.9,
        }
    }
}

crate::models!(climb_houses, ClimbHouse::ALL.iter().map(|&h| climb_house(h)).collect());
crate::models!(
    /// Each as a block under its roof, for the far tiles.
    far_climb_houses,
    ClimbHouse::ALL
        .iter()
        .map(|&house| {
            let mut out = SceneryMeshes::default();
            let s = house.size();
            add(&mut out.wall, WorldMesh::cuboid(v3(0.0, s.y / 2.0 - 0.5, 0.0), v3(s.x * 2.0, s.y + 1.0, s.z * 2.0), V2::ZERO));
            add(&mut out.roof, WorldMesh::roof(v3(0.0, s.y, 0.0), s.x * 2.0, s.z * 2.0, s.x * 2.0 * house.pitch()));
            out
        })
        .collect()
);

fn add(mesh: &mut WorldMesh, other: WorldMesh) {
    mesh.append(&other, &M4::IDENTITY);
}

fn climb_house(kind: ClimbHouse) -> SceneryMeshes {
    let s = kind.size();
    let style = |shutters: bool, finish: Front| HouseStyle {
        pitch: kind.pitch(),
        shutters,
        finish,
        ..HouseStyle::new(s.x * 2.0, s.z * 2.0, s.y)
    };
    match kind {
        ClimbHouse::StoneHouse | ClimbHouse::TallStoneHouse => house(&style(true, Front::Stone)),
        ClimbHouse::PlasterHouse => house(&style(true, Front::Plaster)),
        ClimbHouse::Farmhouse | ClimbHouse::Barn => house(&style(false, Front::Brick)),
        ClimbHouse::Chalet => chalet(s),
        ClimbHouse::Apartments => block(s, 6, false),
        ClimbHouse::PassHotel => block(s, 4, true),
    }
}

/// A stone ground floor, a timber storey and gable over it, a balcony along the front, a broad roof.
fn chalet(s: V3) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (w, l) = (s.x * 2.0, s.z * 2.0);
    let rise = w * 0.48;
    add(&mut out.rock, WorldMesh::cuboid(v3(0.0, 0.9, 0.0), v3(w, 3.8, l), V2::ZERO));
    add(&mut out.trunk, WorldMesh::cuboid(v3(0.0, 4.4, 0.0), v3(w - 0.1, 3.2, l - 0.1), V2::ZERO));
    for end in [-1.0f32, 1.0] {
        add(&mut out.trunk, gable_end(end * (l / 2.0 - 0.05), w - 0.1, 6.0, rise - 0.2));
    }
    add(&mut out.roof, super::house::tiled_roof(v3(0.0, 6.0, 0.0), w + 1.6, l + 1.6, rise + 0.4, 0.16));
    balcony(&mut out, w / 2.0, 3.15, l - 1.2, 1.0);
    let front = Facade { origin: v3(w / 2.0, 0.0, 0.0), normal: v3(1.0, 0.0, 0.0), right: v3(0.0, 0.0, -1.0) };
    door(&mut out, &front, -l * 0.3);
    for along in stride_through_f32(-l / 2.0 + 2.0, l / 2.0 - 1.5, 2.6) {
        if (along + l * 0.3).abs() > 1.0 {
            window(&mut out, &front, along, 1.5, v2(0.9, 1.1), true);
        }
    }
    for along in stride_through_f32(-l / 2.0 + 1.8, l / 2.0 - 1.5, 2.4) {
        window(&mut out, &front, along, 4.6, v2(1.0, 1.4), true);
    }
    out
}

/// A block of `storeys`: a window and a balcony in every bay of its long sides, a low roof, optionally stone below.
fn block(s: V3, storeys: i64, stone_base: bool) -> SceneryMeshes {
    let mut out = SceneryMeshes::default();
    let (w, l, h) = (s.x * 2.0, s.z * 2.0, s.y);
    let storey = h / storeys as f32;
    add(&mut out.wall, WorldMesh::cuboid(v3(0.0, h / 2.0 - 0.5, 0.0), v3(w, h + 1.0, l), V2::ZERO));
    if stone_base {
        add(&mut out.rock, WorldMesh::cuboid(v3(0.0, storey / 2.0 - 0.4, 0.0), v3(w + 0.1, storey + 0.8, l + 0.1), V2::ZERO));
    }
    let rise = w * 0.3;
    add(&mut out.roof, super::house::tiled_roof(v3(0.0, h, 0.0), w + 0.6, l + 0.6, rise, 0.16));
    for end in [-1.0f32, 1.0] {
        add(&mut out.wall, gable_end(end * l / 2.0, w, h, rise - 0.14));
    }
    let bays = (l / 3.2) as i64;
    for side in [-1.0f32, 1.0] {
        let face = Facade { origin: v3(side * w / 2.0, 0.0, 0.0), normal: v3(side, 0.0, 0.0), right: v3(0.0, 0.0, -side) };
        for bay in 0..bays {
            let along = (bay as f32 + 0.5) / bays as f32 * l - l / 2.0;
            for floor in 0..storeys {
                let y = floor as f32 * storey + storey * 0.48;
                if floor == 0 && side > 0.0 && bay == bays / 2 {
                    door(&mut out, &face, along);
                    continue;
                }
                window(&mut out, &face, along, y, v2(1.4, 1.5), stone_base);
            }
        }
        // Balconies run the length of each upper storey.
        for floor in 1..storeys {
            balcony(&mut out, side * w / 2.0, floor as f32 * storey - 0.1, l - 1.0, side);
        }
    }
    out
}

/// A timber balcony off a wall at `x`: its floor and a slatted rail.
fn balcony(out: &mut SceneryMeshes, x: f32, y: f32, length: f32, facing: f32) {
    let depth = 1.2f32;
    let outer = x + facing * depth;
    add(&mut out.trunk, WorldMesh::cuboid(v3(x + facing * depth / 2.0, y, 0.0), v3(depth, 0.16, length), V2::ZERO));
    add(&mut out.trunk, WorldMesh::cuboid(v3(outer, y + 1.0, 0.0), v3(0.08, 0.1, length), V2::ZERO));
    add(&mut out.trunk, WorldMesh::cuboid(v3(outer, y + 0.5, 0.0), v3(0.04, 0.8, length - 0.1), V2::ZERO));
}

/// A triangle of wall under a roof's end, facing ±z.
pub fn gable_end(z: f32, width: f32, base: f32, rise: f32) -> WorldMesh {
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
