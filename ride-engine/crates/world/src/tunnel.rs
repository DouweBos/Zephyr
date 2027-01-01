//! Road tunnels (spec/composites/tunnels.md): a stretch of road that runs under the ground, the hill left standing
//! over it, with a portal at each end. The design marks them on a road in shares of it; the road holds them in metres.

use serde::{Deserialize, Serialize};

/// Metres from the road to the bore's crown.
pub const CROWN_M: f64 = 6.5;
/// The lining's thickness over the crown and walls, metres: the ground must stand above `CROWN_M + LINING_M`.
pub const LINING_M: f64 = 0.6;
/// The stretch in from each portal that stands in the portal's cutting, where the ground may be thin, metres.
pub const PORTAL_ZONE_M: f64 = 15.0;
/// How far out from a portal the cutting narrows to its notch, metres.
pub const APPROACH_M: f64 = 30.0;
/// How far the portal's headwall stands out from where the tunnel starts: its body holds the ground's step there.
pub const PORTAL_SETBACK_M: f64 = 3.0;
/// The clear space beside the paving and its shoulder, each side, metres.
pub const WALKWAY_M: f64 = 1.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TunnelStyle {
    /// Shotcrete collar in a rock face, white LED lamps.
    #[default]
    Rock,
    /// Ashlar headwall with a voussoir arch, sodium lamps.
    Masonry,
}

impl TunnelStyle {
    pub const ALL: [TunnelStyle; 2] = [Self::Rock, Self::Masonry];
    pub const NAMES: [&'static str; 2] = ["rock", "masonry"];

    pub fn named(s: &str) -> Option<Self> {
        Self::NAMES.iter().position(|n| *n == s).map(|i| Self::ALL[i])
    }
    pub fn name(self) -> &'static str {
        Self::NAMES[self as usize]
    }
    pub fn index(self) -> usize {
        self as usize
    }
}

/// A tunnel as the design writes it: shares of its road from the `from` end.
#[derive(Clone, Debug, PartialEq)]
pub struct TunnelPlan {
    pub from: f64,
    pub to: f64,
    pub style: TunnelStyle,
    pub name: Option<String>,
}

/// A tunnel on a built road, or along a route: metres from its start.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Tunnel {
    pub start_m: f64,
    pub end_m: f64,
    #[serde(default)]
    pub style: TunnelStyle,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
}

impl Tunnel {
    pub fn length_m(&self) -> f64 {
        self.end_m - self.start_m
    }
    pub fn contains(&self, metres: f64) -> bool {
        metres >= self.start_m && metres <= self.end_m
    }
    /// Metres in from the nearer portal (negative outside).
    pub fn depth(&self, metres: f64) -> f64 {
        (metres - self.start_m).min(self.end_m - metres)
    }
}

/// How fully `metres` lies in a portal's notch, 0 beyond `APPROACH_M` out, 1 at the portal and inside.
pub fn notch(tunnels: &[Tunnel], metres: f64) -> f64 {
    tunnels
        .iter()
        .map(|t| {
            let out = (t.start_m - metres).max(metres - t.end_m);
            if out <= 0.0 { 1.0 } else { crate::swift::smoothstep(APPROACH_M, 0.0, out) }
        })
        .fold(0.0, f64::max)
}

/// The bore's clear half width for paving of `half_width` with a paved `shoulder`, metres.
pub fn clear_half_width(half_width: f64, shoulder: f64) -> f64 {
    (half_width + shoulder + WALKWAY_M).max(3.6)
}
