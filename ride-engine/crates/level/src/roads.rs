//! `roads.json`: the road graph as the world holds it: junctions, and each road's samples (x, y, height every
//! `SPACING` metres from its `from` end), class, width and surface stretches.

use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Junction {
    pub id: String,
    pub name: String,
    pub x: f64,
    pub y: f64,
    pub elevation_m: f64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Surface {
    pub start_m: f64,
    pub end_m: f64,
    pub surface: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    pub half_width: f64,
    /// Through a town: a boulevard's red cycle lanes, kerbs and footpaths show only on these stretches.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub town: bool,
    /// The paving through a portal gate, drawn the same at both ends of the way through.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub gate: bool,
    /// A sunken lane's stretch (a holle weg).
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub sunken: bool,
    /// A gravel track's class: 1 a doubletrack, 2 a narrow track (`world::surface::TRACK_*`).
    #[serde(default, skip_serializing_if = "is_zero")]
    pub track: u8,
}

fn is_zero(v: &u8) -> bool {
    *v == 0
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Road {
    pub id: usize,
    pub name: String,
    pub from: String,
    pub to: String,
    pub class: String,
    pub half_width: f64,
    pub reach_m: f64,
    /// A bridge deck's kind where the whole road is one (a climb island's link).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub deck: Option<String>,
    pub surfaces: Vec<Surface>,
    /// Where it crosses water, metres from `from`.
    pub bridges: Vec<[f64; 2]>,
    /// Each bridge's kind in `bridges`' order, where the design names any; none: all stone.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub bridge_kinds: Vec<String>,
    /// Where a gravel track fords a brook, metres along.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub fords: Vec<[f64; 2]>,
    /// Where it runs under the ground (spec/composites/tunnels.md).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub tunnels: Vec<Tunnel>,
    /// x, y and height, metres.
    pub samples: Vec<[f64; 3]>,
}

/// A stretch of road under the ground: metres from the road's `from` end, its style (`rock` or `masonry`), its name.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Tunnel {
    pub start_m: f64,
    pub end_m: f64,
    pub style: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Portal {
    pub name: String,
    pub from: String,
    pub to: String,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoadsFile {
    /// The samples' spacing along each road, metres.
    pub spacing_m: f64,
    pub junctions: Vec<Junction>,
    pub roads: Vec<Road>,
    /// Summit Isle's portals, each from the gate a rider rides into to the one they come out of (numbered on from the
    /// roads in this order).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub portals: Vec<Portal>,
    /// The junction and road-change pieces, typed by the engine (`meshes::pieces::RoadPieces`); absent until set.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pieces: Option<serde_json::Value>,
}

impl RoadsFile {
    pub fn parse(text: &str) -> Result<Self, String> {
        serde_json::from_str(text).map_err(|e| format!("roads.json: {e}"))
    }
    pub fn to_text(&self) -> String {
        crate::json::pretty_rows(&serde_json::to_value(self).expect("roads serialise"))
    }
}
