//! What a placed piece of scenery is and a tile's placements (app `Ride/World/Scenery.swift`). Tiles send only where
//! each model stands; the models are Zephyr World's asset files, each naming the kind and variant it stands for.

use crate::simd::{v3, M4, Quat, V4};

/// The renderer draws the asset file whose sidecar names each kind and variant; the order is WorldLink's byte.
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
    /// A harbour's crates, nets, pots and buoys (`place::harbours`).
    HarbourProp, HarbourLight,
    /// A boat lane's stretch through a tile and a haunt of birds, for the life to animate, not models.
    SeaLane, Birds,
    /// The road pieces' fixed parts (`pieces::parts`).
    KerbStone, GatewayPost, Bollard, NameSign,
    /// Summit Isle's portal gates and the veils filling them, a variant per destination (`place::portals`).
    Portal, PortalVeil,
    /// A lock's chamber wall modules (plain, bollard, ladder), its gate leaves and its keeper's house (`place::river_works`).
    LockWall, LockGate, LockHouse,
    /// Heuvelland's landmarks (`place::heuvelland`): a carrée farm, a marl church, a wayside cross (0) or field chapel
    /// (1), a castle ruin and a marl cave's mouth.
    FarmCourt, VillageChurch, WaysideCross, CastleRuin, MarlCave,
    /// A road tunnel's headwall at each end, its lining pieces and its lamps, a variant per style (`place::tunnels`).
    TunnelPortal, TunnelLining, TunnelLamp,
    /// Gravel tracks' furniture: a field gate, a cattle grid, a ford, trail signposts, a fire-road barrier and cairns.
    FieldGate, CattleGrid, Ford, TrailSign, FireBarrier, Cairn,
}

/// The kinds by WorldLink byte as the asset files' sidecars name them (`"replaces": "climbHouse-2"`).
pub const KIND_NAMES: [&str; 78] = [
    "broadleaf", "shrub", "conifer", "poplar", "rock", "house", "windmill", "lighthouse", "lampPost", "stoneWall", "railing",
    "kmMarker", "hairpinSign", "summitTower", "pier", "deck", "pylon", "cable", "belfry", "chapel", "beacon", "fort", "refuge",
    "marketHall", "sprintBanner", "climbBanner", "boat", "farHouse", "segmentBoard", "startLine", "finishLine", "quay", "parapet",
    "snowPole", "vineBlock", "tussock", "pool", "fan", "cow", "sheep", "sailboat", "flag", "bunting", "sails", "horse", "digit",
    "climbHouse", "farClimbHouse", "climbFeature", "snowBank", "serac", "harbourProp", "harbourLight", "seaLane", "birds",
    "kerbStone", "gatewayPost", "bollard", "nameSign", "portal", "portalVeil", "lockWall", "lockGate", "lockHouse",
    "farmCourt", "villageChurch", "waysideCross", "castleRuin", "marlCave",
    "tunnelPortal", "tunnelLining", "tunnelLamp",
    "fieldGate", "cattleGrid", "ford", "trailSign", "fireBarrier", "cairn",
];

impl SceneryKind {
    /// The kind for its WorldLink byte.
    pub fn from_raw(raw: u8) -> Option<SceneryKind> {
        use SceneryKind::*;
        const ALL: [SceneryKind; 78] = [
            Broadleaf, Shrub, Conifer, Poplar, Rock, House, Windmill, Lighthouse, LampPost, StoneWall, Railing, KmMarker,
            HairpinSign, SummitTower, Pier, Deck, Pylon, Cable, Belfry, Chapel, Beacon, Fort, Refuge, MarketHall, SprintBanner,
            ClimbBanner, Boat, FarHouse, SegmentBoard, StartLine, FinishLine, Quay, Parapet, SnowPole, VineBlock, Tussock, Pool,
            Fan, Cow, Sheep, Sailboat, Flag, Bunting, Sails, Horse, Digit, ClimbHouse, FarClimbHouse, ClimbFeature, SnowBank,
            Serac, HarbourProp, HarbourLight, SeaLane, Birds, KerbStone, GatewayPost, Bollard, NameSign, Portal, PortalVeil,
            LockWall, LockGate, LockHouse,
            FarmCourt, VillageChurch, WaysideCross, CastleRuin, MarlCave,
            TunnelPortal, TunnelLining, TunnelLamp,
            FieldGate, CattleGrid, Ford, TrailSign, FireBarrier, Cairn,
        ];
        ALL.get(raw as usize).copied()
    }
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

