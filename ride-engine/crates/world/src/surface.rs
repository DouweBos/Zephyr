//! What roads are made of (ZephyrKit `RoadSurface`, `SurfaceLayout`).

use crate::design::{Centre, RoadPlan};
use crate::road::{Road, ROAD_HALF_WIDTH};
use crate::swift::SeededRandom;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord, Default, Serialize, Deserialize)]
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
    /// Concrete slab lanes (betonplaten): Heuvelland's farm roads, joints every few metres.
    Concrete,
}

impl RoadSurface {
    pub const ALL: [RoadSurface; 7] = [Self::Asphalt, Self::Worn, Self::Cobbles, Self::Gravel, Self::Bricks, Self::Boardwalk, Self::Concrete];

    pub fn from_raw(raw: u8) -> Option<Self> {
        Self::ALL.get(raw as usize).copied()
    }

    /// The share of `crr` lost to vibration: everything a rough surface adds over asphalt.
    pub fn vibration_crr(self) -> f64 {
        match self {
            Self::Asphalt | Self::Boardwalk => 0.0,
            _ => self.crr() - Self::Asphalt.crr(),
        }
    }

    pub fn named(s: &str) -> Option<Self> {
        Some(match s {
            "cobbles" => Self::Cobbles,
            "gravel" => Self::Gravel,
            "bricks" => Self::Bricks,
            "worn" => Self::Worn,
            "boardwalk" => Self::Boardwalk,
            "asphalt" => Self::Asphalt,
            "concrete" => Self::Concrete,
            _ => return None,
        })
    }

    pub fn name(self) -> &'static str {
        ["asphalt", "worn", "cobbles", "gravel", "bricks", "boardwalk", "concrete"][self as usize]
    }

    /// Gravel tracks and the boardwalk are narrower than any road they're laid on: half their width, metres.
    pub fn narrow_half_width(self) -> Option<f64> {
        match self {
            Self::Gravel => Some(2.1),
            Self::Boardwalk => Some(2.2),
            _ => None,
        }
    }

    /// Metres from the centre line to where the verge begins on a road of this half-width.
    pub fn verge_m(self, half_width: f64) -> f64 {
        let main = half_width > ROAD_HALF_WIDTH - 0.5;
        let kerbed = half_width > 2.95;
        match self {
            Self::Gravel => 2.6,
            Self::Boardwalk => 6.0,
            Self::Asphalt | Self::Worn | Self::Concrete => {
                if main { half_width + 2.7 } else { half_width + 0.3 }
            }
            Self::Cobbles | Self::Bricks => {
                if main {
                    half_width + 2.7
                } else if kerbed {
                    half_width + 1.8
                } else {
                    half_width + 0.3
                }
            }
        }
    }

    /// Rolling resistance for road tyres, vibration included (spec/engine/ride-simulation.md).
    pub fn crr(self) -> f64 {
        match self {
            Self::Asphalt => 0.004,
            Self::Boardwalk | Self::Concrete => 0.005,
            Self::Worn | Self::Bricks => 0.006,
            Self::Cobbles => 0.011,
            Self::Gravel => 0.012,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SurfaceStretch {
    pub start_m: f64,
    pub end_m: f64,
    pub surface: RoadSurface,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default = "main_half_width")]
    pub half_width: f64,
    /// Through a town: a boulevard's red cycle lanes, kerbs and footpaths show only on these stretches.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub town: bool,
    /// The paving through a portal gate (`hub::pave_gate`), drawn the same at both ends of the way through.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub gate: bool,
    /// Sunk between steep banks under a canopy (a holle weg): the ground and the roadside trees are built for it.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub sunken: bool,
}

fn main_half_width() -> f64 {
    ROAD_HALF_WIDTH
}

impl SurfaceStretch {
    pub fn new(start_m: f64, end_m: f64, surface: RoadSurface, name: Option<String>, half_width: f64) -> Self {
        Self { start_m, end_m, surface, name, half_width, town: false, gate: false, sunken: false }
    }
    pub fn length_m(&self) -> f64 {
        self.end_m - self.start_m
    }
}

/// Village centres paved round their junctions, out to this far along each road (from the world's own design).
pub type Centres = HashMap<String, (RoadSurface, f64)>;

pub fn village_centres(centres: &[Centre]) -> Centres {
    centres.iter().filter_map(|c| RoadSurface::named(&c.paving).map(|s| (c.junction.clone(), (s, c.metres)))).collect()
}

/// Through a village the narrower roads open out to a street with kerbs and footpaths.
pub const VILLAGE_HALF_WIDTH: f64 = 3.0;

/// A road's surfaces from its `from` end, covering it end to end with no gaps.
pub fn stretches(road: &Road, plan: &RoadPlan, centres: &Centres) -> Vec<SurfaceStretch> {
    let covered = cover(&laid(road, plan, centres), road.length_m(), road.half_width)
        .into_iter()
        .map(|s| {
            let hw = crate::swift::smin(s.half_width, s.surface.narrow_half_width().unwrap_or(f64::INFINITY));
            SurfaceStretch { half_width: hw, ..s }
        })
        .collect();
    let length = road.length_m();
    let town: Vec<(f64, f64)> = plan.town.iter().map(|&(a, b)| (a * length, b * length)).collect();
    let sunken: Vec<(f64, f64)> = plan.sunken.iter().map(|&(a, b)| (a * length, b * length)).collect();
    sunk(in_towns(covered, &town), &sunken)
}

/// The stretches cut where a sunken lane begins and ends, those inside flagged `sunken`.
pub fn sunk(stretches: Vec<SurfaceStretch>, sunken: &[(f64, f64)]) -> Vec<SurfaceStretch> {
    if sunken.is_empty() {
        return stretches;
    }
    let inside = |m: f64| sunken.iter().any(|&(a, b)| a <= m && m < b);
    let mut out = vec![];
    for s in stretches {
        let mut cuts: Vec<f64> = sunken.iter().flat_map(|&(a, b)| [a, b]).filter(|&c| c > s.start_m + 0.01 && c < s.end_m - 0.01).collect();
        cuts.sort_by(|a, b| a.total_cmp(b));
        let mut from = s.start_m;
        for to in cuts.into_iter().chain([s.end_m]) {
            out.push(SurfaceStretch { start_m: from, end_m: to, sunken: inside((from + to) / 2.0), ..s.clone() });
            from = to;
        }
    }
    out
}

/// The stretches cut where a town begins and ends, those inside flagged `town`; an edge within `SNAP_M` of where the
/// surface already changes (a village's paving) moves there, so the road changes once.
pub fn in_towns(stretches: Vec<SurfaceStretch>, town: &[(f64, f64)]) -> Vec<SurfaceStretch> {
    const SNAP_M: f64 = 50.0;
    if town.is_empty() {
        return stretches;
    }
    let edges: Vec<f64> = stretches.iter().skip(1).map(|s| s.start_m).collect();
    let snap = |c: f64| edges.iter().copied().filter(|e| (e - c).abs() < SNAP_M).min_by(|a, b| (a - c).abs().total_cmp(&(b - c).abs())).unwrap_or(c);
    let town: Vec<(f64, f64)> = town.iter().map(|&(a, b)| (snap(a), snap(b))).collect();
    let town = &town[..];
    let inside = |m: f64| town.iter().any(|&(a, b)| a <= m && m < b);
    let mut out = vec![];
    for s in stretches {
        let mut cuts: Vec<f64> = town.iter().flat_map(|&(a, b)| [a, b]).filter(|&c| c > s.start_m + 0.01 && c < s.end_m - 0.01).collect();
        cuts.sort_by(|a, b| a.total_cmp(b));
        let mut from = s.start_m;
        for to in cuts.into_iter().chain([s.end_m]) {
            out.push(SurfaceStretch { start_m: from, end_m: to, town: inside((from + to) / 2.0), ..s.clone() });
            from = to;
        }
    }
    out
}

pub fn laid(road: &Road, plan: &RoadPlan, centres: &Centres) -> Vec<SurfaceStretch> {
    let length = road.length_m();
    let mut laid = vec![];
    if plan.patched {
        let mut rng = SeededRandom::new(0x5EED_0000u64.wrapping_add(road.id as u64));
        let mut at = rng.closed(300.0, 900.0);
        while at < length - 400.0 {
            let span = rng.closed(150.0, 450.0);
            laid.push(SurfaceStretch::new(at, crate::swift::smin(length, at + span), RoadSurface::Worn, None, road.half_width));
            at += span + rng.closed(800.0, 2200.0);
        }
    }
    for sector in &plan.sectors {
        let Some(surface) = RoadSurface::named(&sector.surface) else { continue };
        laid.push(SurfaceStretch::new(sector.from * length, sector.to * length, surface, sector.name.clone(), road.half_width));
    }
    let wide = crate::swift::smax(road.half_width, VILLAGE_HALF_WIDTH);
    if let Some(&(surface, metres)) = centres.get(&road.from) {
        laid.push(SurfaceStretch::new(0.0, crate::swift::smin(length / 2.0, metres), surface, None, wide));
    }
    if let Some(&(surface, metres)) = centres.get(&road.to) {
        laid.push(SurfaceStretch::new(crate::swift::smax(length / 2.0, length - metres), length, surface, None, wide));
    }
    laid
}

/// Later stretches win where they overlap; asphalt fills the rest.
pub fn cover(laid: &[SurfaceStretch], length: f64, half_width: f64) -> Vec<SurfaceStretch> {
    let mut cuts: Vec<f64> = [0.0, length].into_iter().chain(laid.iter().flat_map(|s| [s.start_m, s.end_m])).collect();
    cuts.retain(|&c| c >= 0.0 && c <= length);
    cuts.sort_by(|a, b| a.partial_cmp(b).unwrap());
    cuts.dedup_by(|a, b| a == b);
    let mut out: Vec<SurfaceStretch> = vec![];
    for w in cuts.windows(2) {
        let (a, b) = (w[0], w[1]);
        if b - a <= 0.01 {
            continue;
        }
        let mid = (a + b) / 2.0;
        let top = laid.iter().rev().find(|s| s.start_m <= mid && mid < s.end_m);
        let surface = top.map(|t| t.surface).unwrap_or(RoadSurface::Asphalt);
        let name = top.and_then(|t| t.name.clone());
        let width = top.map(|t| t.half_width).unwrap_or(half_width);
        if let Some(last) = out.last_mut() {
            if last.surface == surface && last.name == name && last.half_width == width {
                last.end_m = b;
                continue;
            }
        }
        out.push(SurfaceStretch::new(a, b, surface, name, width));
    }
    out
}
