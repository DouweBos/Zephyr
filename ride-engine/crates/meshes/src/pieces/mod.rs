//! The road's pieces (spec `island-level.md`, Pieces): each junction and each change of surface or drawn class is a
//! piece picked from a reusable set, so ribbons stop short of a junction and a patch with rounded kerbs fills the gap,
//! and a road change tapers over 8 to 15 m. The descriptions are plain serde types the level's `roads.json` embeds.

pub mod change;
pub mod junction;
mod junction_build;
pub mod junction_mesh;
pub mod markings;
mod refine;
pub mod parts;

use crate::road_profile;
use crate::World;
use serde::{Deserialize, Serialize};
use std::sync::Arc;
use world::road::{Road, RoadClass};
use world::surface::RoadSurface;

/// A junction's piece type.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum JunctionKind {
    /// Two roads continuing into each other at a node: no piece, the ribbons run to the node.
    Through,
    T,
    Crossroads,
    YFork,
    ShallowMerge,
    MiniRoundabout,
    TownSquare,
}

/// What a junction's piece is made with: its type and the parameters the author can set.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JunctionPiece {
    pub junction: String,
    pub kind: JunctionKind,
    /// The main road's two arms (`ArmRef`s) whose lines run through; empty when every arm gives way.
    #[serde(default)]
    pub main: Vec<ArmRef>,
    /// Kerb corners' radius, metres; zero takes the arms' classes' radius.
    #[serde(default)]
    pub corner_radius_m: f64,
    /// What the patch is paved with.
    pub surface: RoadSurface,
}

/// One arm of a junction: a road and which end of it meets the junction.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ArmRef {
    pub road: usize,
    /// The road's `from` end (its metre 0) meets the junction.
    pub at_start: bool,
}

/// A road-change piece's type.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ChangeKind {
    /// Polder or country tarmac into a village's kerbed paving: narrows, a band of setts, the kerb begins, the lines end.
    TownGateway,
    /// Asphalt to bricks (or back) on a road of one class: a kerbed threshold band, the widths tapering.
    Threshold,
    /// Asphalt to gravel or cobbles: the surfaces meet along a ragged, feathered edge.
    Feathered,
    /// Onto or off a bridge's deck.
    BridgeApproach,
    /// Any other change of class or width: a plain taper.
    Taper,
}

/// A road change: where along its road it sits, how long, and what it joins.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChangePiece {
    pub road: usize,
    pub kind: ChangeKind,
    /// Where the piece begins and ends, metres from the road's `from`; the change itself sits at `at_m`.
    pub start_m: f64,
    pub at_m: f64,
    pub end_m: f64,
    /// A raised table across the change (town gateways).
    #[serde(default)]
    pub raised_table: bool,
    /// A name sign each side (town gateways).
    #[serde(default)]
    pub name_sign: bool,
}

/// Every piece on the island: what `roads.json` will carry, worked out from the roads until the level is the source.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoadPieces {
    pub junctions: Vec<JunctionPiece>,
    pub changes: Vec<ChangePiece>,
}

/// The island's pieces.
pub fn pieces(w: &World) -> RoadPieces {
    RoadPieces { junctions: junctions(w).to_vec(), changes: changes(w).to_vec() }
}

/// Each junction's piece, picked once per world: the type the level's `roads.json` names for it, else the pick's.
pub fn junctions(w: &World) -> Arc<Vec<JunctionPiece>> {
    w.memo("junction_pieces", |w| {
        let named = w.level.as_ref().map(|l| l.junction_kinds()).unwrap_or_default();
        let mut seen = std::collections::HashSet::new();
        w.map
            .junctions
            .iter()
            .filter(|j| seen.insert(j.id.clone()))
            .filter_map(|j| junction::pick(w, &j.id, named.get(&j.id).copied()))
            .collect()
    })
}

/// Each road change's piece, found once per world.
pub fn changes(w: &World) -> Arc<Vec<ChangePiece>> {
    w.memo("change_pieces", change::find)
}

/// The built junction pieces, their geometry worked out once per world: what tiles, trimming and riders read.
pub fn built(w: &World) -> Arc<Vec<junction::Built>> {
    w.memo("junction_pieces_built", |w| junctions(w).iter().filter_map(|p| junction::build(w, p)).collect())
}

/// The ground riders may use through a junction: its piece's carriageway outline, counter-clockwise, island metres.
/// The riders' room is to be measured against it (`world::rider_pose`).
pub fn drivable_outline(w: &World, junction: &str) -> Option<Vec<(f64, f64)>> {
    built(w).iter().find(|b| b.piece.junction == junction).map(|b| b.outline.clone())
}

/// How far from each end a road's ribbon stops for the junction piece there, metres: (from end, to end).
pub fn trims(w: &World) -> Arc<Vec<(f64, f64)>> {
    w.memo("road_trims", |w| {
        let mut out = vec![(0.0, 0.0); w.map.roads.len()];
        for b in built(w).iter() {
            for arm in &b.arms {
                let t = &mut out[arm.arm.road];
                if arm.arm.at_start { t.0 = arm.reach } else { t.1 = arm.reach }
            }
        }
        out
    })
}

/// Where a road's carriageway ends either side of the centre, metres, as drawn at `along`: the edge the kerb or verge
/// begins at.
pub fn carriageway(road: &Road, along: f64) -> f64 {
    let (surface, class) = (road.surface_at(along), road_profile::drawn_class(road, along));
    edge_of(surface, class)
}

pub fn edge_of(surface: RoadSurface, class: RoadClass) -> f64 {
    match surface {
        s if s.is_gravel() && !matches!(class, RoadClass::Doubletrack | RoadClass::NarrowTrack) => 2.1,
        RoadSurface::Boardwalk => road_profile::BOARDWALK_EDGE,
        _ => road_profile::left(surface, class)[1].0 + 0.07,
    }
}

/// A rank for picking a junction's main road: wider classes first, then tarmac over paving and gravel.
pub fn rank(road: &Road, along: f64) -> f64 {
    let class = match road.road_class {
        RoadClass::Boulevard | RoadClass::Main | RoadClass::Gate => 6.0,
        RoadClass::Coast | RoadClass::Pass => 5.0,
        RoadClass::Country | RoadClass::Polder => 4.0,
        RoadClass::Dyke => 3.0,
        RoadClass::Lane | RoadClass::Doubletrack | RoadClass::NarrowTrack => 2.0,
    };
    let surface = match road.surface_at(along) {
        RoadSurface::Asphalt | RoadSurface::Worn | RoadSurface::Concrete => 0.5,
        RoadSurface::Bricks | RoadSurface::Cobbles => 0.3,
        _ => 0.0,
    };
    class + surface
}
