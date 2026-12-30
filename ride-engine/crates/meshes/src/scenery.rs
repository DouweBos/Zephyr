//! What a placed piece of scenery is, its models' meshes by material, and a tile's placements (app
//! `Ride/World/Scenery.swift`). Tiles send only where each model stands, so placement records instances alone.

use crate::mesh::WorldMesh;
use crate::simd::{v3, M4, Quat, V4};

/// The renderer draws its own model for each kind; the order is WorldLink's byte.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
#[repr(u8)]
pub enum SceneryKind {
    Broadleaf, Shrub, Conifer, Poplar, Rock, House, Windmill, Lighthouse, LampPost, StoneWall, Railing,
    KmMarker, HairpinSign, SummitTower, Pier, Deck, Pylon, Cable,
    Belfry, Chapel, Beacon, Fort, Refuge, MarketHall, SprintBanner, ClimbBanner, Boat, FarHouse,
    SegmentBoard, StartLine, FinishLine, Quay, Parapet, SnowPole, VineBlock, Tussock, Pool,
    Fan, Cow, Sheep, Sailboat, Flag, Bunting, Sails, Horse,
    /// A sign's glyph, 0 to 9 then "%".
    Digit,
    ClimbHouse, FarClimbHouse, ClimbFeature, SnowBank,
    Serac,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SceneryInstance {
    pub kind: SceneryKind,
    pub variant: u8,
    pub transform: M4,
}

/// A tile's placements, in the order Swift's `SceneryMeshes.place` records them.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct TileScenery {
    pub instances: Vec<SceneryInstance>,
}

impl TileScenery {
    pub fn place(&mut self, kind: SceneryKind, variant: usize, transform: M4) {
        self.instances.push(SceneryInstance { kind, variant: variant as u8, transform });
    }
}

/// A model, one mesh per material.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct SceneryMeshes {
    pub foliage: WorldMesh,
    pub leaves: WorldMesh,
    pub needles: WorldMesh,
    pub conifer: WorldMesh,
    pub trunk: WorldMesh,
    pub rock: WorldMesh,
    pub wall: WorldMesh,
    pub iron: WorldMesh,
    pub roof: WorldMesh,
    pub glass: WorldMesh,
    /// Painted signs and road markings: white, sprint green and climb red.
    pub paint: WorldMesh,
    pub sprint_paint: WorldMesh,
    pub climb_paint: WorldMesh,
}

/// A material of `SceneryMeshes`, Swift's key paths into it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Part {
    Foliage, Leaves, Needles, Conifer, Trunk, Rock, Wall, Iron, Roof, Glass, Paint, SprintPaint, ClimbPaint,
}

impl Part {
    pub const ALL: [Part; 13] = [
        Part::Foliage, Part::Leaves, Part::Needles, Part::Conifer, Part::Trunk, Part::Rock, Part::Wall, Part::Iron,
        Part::Roof, Part::Glass, Part::Paint, Part::SprintPaint, Part::ClimbPaint,
    ];

    pub fn name(self) -> &'static str {
        ["foliage", "leaves", "needles", "conifer", "trunk", "rock", "wall", "iron", "roof", "glass", "paint", "sprintPaint", "climbPaint"]
            [self as usize]
    }
}

impl SceneryMeshes {
    pub fn part(&self, p: Part) -> &WorldMesh {
        match p {
            Part::Foliage => &self.foliage,
            Part::Leaves => &self.leaves,
            Part::Needles => &self.needles,
            Part::Conifer => &self.conifer,
            Part::Trunk => &self.trunk,
            Part::Rock => &self.rock,
            Part::Wall => &self.wall,
            Part::Iron => &self.iron,
            Part::Roof => &self.roof,
            Part::Glass => &self.glass,
            Part::Paint => &self.paint,
            Part::SprintPaint => &self.sprint_paint,
            Part::ClimbPaint => &self.climb_paint,
        }
    }

    pub fn part_mut(&mut self, p: Part) -> &mut WorldMesh {
        match p {
            Part::Foliage => &mut self.foliage,
            Part::Leaves => &mut self.leaves,
            Part::Needles => &mut self.needles,
            Part::Conifer => &mut self.conifer,
            Part::Trunk => &mut self.trunk,
            Part::Rock => &mut self.rock,
            Part::Wall => &mut self.wall,
            Part::Iron => &mut self.iron,
            Part::Roof => &mut self.roof,
            Part::Glass => &mut self.glass,
            Part::Paint => &mut self.paint,
            Part::SprintPaint => &mut self.sprint_paint,
            Part::ClimbPaint => &mut self.climb_paint,
        }
    }

    pub fn triangle_count(&self) -> usize {
        Part::ALL.iter().map(|&p| self.part(p).triangle_count()).sum()
    }

    pub fn append(&mut self, other: &SceneryMeshes, transform: &M4) {
        for p in Part::ALL {
            self.part_mut(p).append(other.part(p), transform);
        }
    }

    /// A model merged into another, as `SceneryMeshes.place` does for a model built from models (no instance).
    pub fn place(&mut self, kind: SceneryKind, model: &SceneryMeshes, transform: &M4) {
        let walls = self.wall.positions.len();
        self.append(model, transform);
        if kind == SceneryKind::House || kind == SceneryKind::FarHouse {
            let wash = crate::simd::v2(facade(transform) as f32, 1.0);
            for uv in &mut self.wall.uvs[walls..] {
                *uv = wash;
            }
        }
    }

    /// The parts by name, as WorldLink's `model` lists them.
    pub fn parts(&self) -> impl Iterator<Item = (&'static str, &WorldMesh)> {
        Part::ALL.into_iter().map(|p| (p.name(), self.part(p)))
    }
}

/// Which of Zephyr World's limewashes a house wears, by where it stands.
pub fn facade(transform: &M4) -> i64 {
    let o = transform.cols[3];
    (((o.x * 0.37) as i64) * 31 + ((o.z * 0.29) as i64) * 17).abs() % 8
}

/// Scenery's `place(x, y, h, turn:, scale:)`: turned about y, scaled, standing at the island point.
pub fn place(x: f64, y: f64, h: f64, turn: f32, scale: f32) -> M4 {
    let mut m = M4::from_quat(Quat::angle_axis(turn, v3(0.0, 1.0, 0.0)));
    m.cols[0] *= scale;
    m.cols[1] *= scale;
    m.cols[2] *= scale;
    m.cols[3] = V4::new(x as f32, h as f32, -y as f32, 1.0);
    m
}

