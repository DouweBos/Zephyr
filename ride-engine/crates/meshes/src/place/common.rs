//! Small helpers shared by the placement files.


use crate::scenery::SceneryKind;
use world::road::Road;
use world::route::SPACING;

pub use crate::scenery::place;

/// What grows at a spot, as `Scenery.Choice` (its models aren't needed: tiles send placements).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Choice {
    pub kind: SceneryKind,
    pub variant: usize,
    pub scale: f32,
}

impl Choice {
    pub fn new(kind: SceneryKind, variant: usize) -> Self {
        Self { kind, variant, scale: 1.0 }
    }
}

/// A point along a road between its samples, with the way it runs (`Scenery.point(on:at:)`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct StreetPoint {
    pub x: f64,
    pub y: f64,
    pub elevation: f64,
    pub heading: f64,
}

pub fn point(road: &Road, metres: f64) -> StreetPoint {
    let i = 0i64.max((road.samples.len() as i64 - 2).min((metres / SPACING) as i64)) as usize;
    let t = metres / SPACING - i as f64;
    let (a, b) = (road.samples[i], road.samples[i + 1]);
    StreetPoint {
        x: a.x + (b.x - a.x) * t,
        y: a.y + (b.y - a.y) * t,
        elevation: a.elevation_m + (b.elevation_m - a.elevation_m) * t,
        heading: (b.y - a.y).atan2(b.x - a.x),
    }
}

