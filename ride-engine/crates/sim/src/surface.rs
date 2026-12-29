//! What a road is made of and where the timed segments are, as a route carries them (ZephyrKit `World/RoadSurface.swift`,
//! `World/Segments.swift`).

use serde::{Deserialize, Serialize};

/// A main road's half-width, metres (`WorldMap.roadHalfWidth`).
pub const ROAD_HALF_WIDTH: f64 = 4.6;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
#[repr(u8)]
pub enum RoadSurface {
    #[default]
    Asphalt = 0,
    Worn,
    Cobbles,
    Gravel,
    Bricks,
    Boardwalk,
}

impl RoadSurface {
    pub const ALL: [RoadSurface; 6] = [Self::Asphalt, Self::Worn, Self::Cobbles, Self::Gravel, Self::Bricks, Self::Boardwalk];

    /// Rolling resistance for 25–28 mm tyres at 27.5 km/h, vibration included: what the trainer gets in SIM.
    pub fn crr(self) -> f64 {
        match self {
            Self::Asphalt => 0.004,
            Self::Boardwalk => 0.005,
            Self::Worn | Self::Bricks => 0.006,
            Self::Cobbles => 0.011,
            Self::Gravel => 0.012,
        }
    }

    /// The share of `crr` lost to vibration: everything a rough surface adds over asphalt.
    pub fn vibration_crr(self) -> f64 {
        match self {
            Self::Asphalt | Self::Boardwalk => 0.0,
            _ => self.crr() - Self::Asphalt.crr(),
        }
    }

    pub fn narrow_half_width(self) -> Option<f64> {
        match self {
            Self::Gravel => Some(2.1),
            Self::Boardwalk => Some(2.2),
            _ => None,
        }
    }

    pub fn from_raw(raw: u8) -> Option<Self> {
        Self::ALL.get(raw as usize).copied()
    }
}

/// A stretch of one surface along a route, in metres.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SurfaceStretch {
    pub start_m: f64,
    pub end_m: f64,
    pub surface: RoadSurface,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default = "main_half_width")]
    pub half_width: f64,
}

fn main_half_width() -> f64 {
    ROAD_HALF_WIDTH
}

impl SurfaceStretch {
    pub fn length_m(&self) -> f64 {
        self.end_m - self.start_m
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SegmentKind {
    Sprint,
    Climb,
    Sector,
}

/// A timed stretch of road, ridden one way along one road.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Segment {
    pub id: String,
    pub name: String,
    pub kind: SegmentKind,
    pub road: i64,
    pub start_m: f64,
    pub end_m: f64,
    pub gain_m: f64,
    pub average_grade: f64,
    pub surface: RoadSurface,
}

impl Segment {
    pub fn length_m(&self) -> f64 {
        (self.end_m - self.start_m).abs()
    }
}

/// A segment where a route rides it, in route metres from the start of a lap.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RouteSegment {
    pub segment: Segment,
    pub start_m: f64,
    pub end_m: f64,
}

impl RouteSegment {
    pub fn id(&self) -> &str {
        &self.segment.id
    }

    pub fn length_m(&self) -> f64 {
        self.end_m - self.start_m
    }
}

/// One way along a road of the island's network.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Traversal {
    pub road: i64,
    pub forward: bool,
}

/// A kilometre of a climb as its roadside board reads it.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ClimbKilometre {
    pub start_m: f64,
    pub end_m: f64,
    pub km_to_go: i64,
    pub grade: f64,
}

impl ClimbKilometre {
    pub const MINIMUM_CLIMB_M: f64 = 2000.0;

    /// A board every whole kilometre back from `top_m`, each reading the kilometre ahead.
    pub fn boards(foot_m: f64, top_m: f64, elevation: impl Fn(f64) -> f64) -> Vec<ClimbKilometre> {
        if top_m - foot_m < Self::MINIMUM_CLIMB_M {
            return vec![];
        }
        let count = ((top_m - foot_m) / 1000.0) as i64;
        (1..=count)
            .rev()
            .map(|k| {
                let start = top_m - k as f64 * 1000.0;
                let end = start + 1000.0;
                ClimbKilometre { start_m: start, end_m: end, km_to_go: k, grade: (elevation(end) - elevation(start)) / 1000.0 }
            })
            .collect()
    }
}
