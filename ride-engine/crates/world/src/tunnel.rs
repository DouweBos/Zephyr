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
/// How high each style's portal face may stand over the road: a rock face reaches the hill up to its highest, a
/// masonry headwall stands to its parapet; where the hill is lower the ground is built up behind the face, metres.
pub const FACE_LOW_M: [f64; 2] = [9.0, 9.0];
pub const FACE_HIGH_M: [f64; 2] = [14.0, 9.0];
/// Where a rock face's crown, stretched to the hill, stands on its lower face over the collar, metres over the road.
pub const FACE_BENCH_M: f64 = 8.2;
/// Half a portal face's width as modelled for a 5 m clear half width; the world stretches it with the bore.
pub const FACE_HALF_M: f64 = 13.0;
/// How steeply the ground climbs from a portal face's top back to the hill.
pub const OVER_FACE_SLOPE: f64 = 0.9;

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
    /// Metres behind the nearer portal's face (negative in front of it).
    pub fn behind_face(&self, metres: f64) -> f64 {
        self.depth(metres) + PORTAL_SETBACK_M
    }
}

/// How high a portal's face stands over its road with the hill `hill` metres over the road at it.
pub fn face_top(style: TunnelStyle, hill: f64) -> f64 {
    hill.clamp(FACE_LOW_M[style.index()], FACE_HIGH_M[style.index()])
}

/// The ground over a tunnel `behind` metres behind a portal's face of `top` metres and `lateral` metres off its road:
/// brought down to meet the face's top, so no ground hangs open over it, or built up behind it where the hill is low,
/// then back to the hill beyond its sides and deeper in.
pub fn over_portal(clear_half: f64, top: f64, behind: f64, lateral: f64, road: f64, raw: f64) -> f64 {
    use crate::swift::smoothstep;
    let past = (behind - FACE_RISE_M[1]).max(0.0);
    let cap = road + top - 0.3 + OVER_FACE_SLOPE * past;
    let floor = road + top - 0.3 - 0.7 * past;
    let half = FACE_HALF_M * clear_half / 5.0;
    let w = smoothstep(half, half - 3.0, lateral) * smoothstep(PORTAL_ZONE_M, PORTAL_ZONE_M - 5.0, behind);
    let to = raw.min(cap).max(floor);
    raw + (to - raw) * w
}

/// Metres behind a face the ground leaves the notch and reaches the hill over it, inside the 3.5 m of the face's body, so
/// no ground cell straddling the face leans out in front of it.
pub const FACE_RISE_M: [f64; 2] = [1.0, 2.5];

/// How far the ground `behind` a face has left the notch for the hill, 0 to 1.
pub fn face_rise(behind: f64) -> f64 {
    crate::swift::smoothstep(FACE_RISE_M[0], FACE_RISE_M[1], behind)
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
