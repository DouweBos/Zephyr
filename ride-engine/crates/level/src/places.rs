//! `places.json` and `water.json`: what the world is laid out round besides its roads, as the generator placed it, so
//! the engine needs no design: the towns by their junctions, the landmarks, the climb islands' bridges, the glaciers'
//! tongues, and the rivers, canals and lakes (kilometres, as the design writes them).

use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Town {
    pub junction: String,
    /// `harbour`, `market`, `village` or `hamlet`.
    pub kind: String,
    /// How it builds, `limburg`; absent for the plain style.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub style: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Landmark {
    pub kind: String,
    pub name: String,
    pub x: f64,
    pub y: f64,
    pub heading: f64,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub span_m: f64,
    #[serde(default, skip_serializing_if = "is_zero_i")]
    pub metres_to_go: i64,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub grade: f64,
}

fn is_zero(v: &f64) -> bool {
    *v == 0.0 && v.is_sign_positive()
}

fn is_zero_i(v: &i64) -> bool {
    *v == 0
}

/// Where a classic climb's island lies off Aeolia: the bridge from its bridgehead to the climb's foot.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClimbIsland {
    pub id: String,
    pub bridgehead: String,
    /// The bridge's kind, as the design names it.
    pub bridge: String,
    pub bridge_name: String,
    /// The climb's foot, kilometres.
    pub foot: [f64; 2],
    /// Degrees.
    pub heading: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub foot_elevation_m: Option<f64>,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlacesFile {
    pub towns: Vec<Town>,
    pub landmarks: Vec<Landmark>,
    pub climbs: Vec<ClimbIsland>,
    /// The glaciers' tongues, each from its head to its snout: x, y and half its width, metres.
    #[serde(default)]
    pub glaciers: Vec<Vec<[f64; 3]>>,
}

impl PlacesFile {
    pub fn parse(text: &str) -> Result<Self, String> {
        serde_json::from_str(text).map_err(|e| format!("places.json: {e}"))
    }
    pub fn to_text(&self) -> String {
        crate::json::pretty_rows(&serde_json::to_value(self).expect("places serialise"))
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct River {
    pub name: String,
    pub canal: bool,
    /// Its valley's width and depth where it carves one, else empty.
    pub valley: Vec<f64>,
    /// x and y in kilometres, the water's level and width in metres.
    pub line: Vec<Vec<f64>>,
    /// Water held above the land: crest over the water, its width and both slopes (1:n), metres.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub banks: Option<Banks>,
    /// Metres a second down the line.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub flow: f64,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub structures: Vec<Structure>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Banks {
    pub freeboard: f64,
    pub crest: f64,
    pub slope: f64,
    pub inner: f64,
    /// `both`, `left` or `right` of the line as it runs.
    pub sides: String,
}

/// A lock, sluice, weir or pont: a point index of the river's line plus a share toward the next.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Structure {
    pub at: f64,
    pub kind: String,
    pub name: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub chamber: Option<[f64; 2]>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Lake {
    pub name: String,
    pub level: f64,
    /// Kilometres.
    pub polygon: Vec<Vec<f64>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub outflow: Option<String>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub natural: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WaterFile {
    pub rivers: Vec<River>,
    pub lakes: Vec<Lake>,
}

impl WaterFile {
    pub fn parse(text: &str) -> Result<Self, String> {
        serde_json::from_str(text).map_err(|e| format!("water.json: {e}"))
    }
    pub fn to_text(&self) -> String {
        crate::json::pretty_rows(&serde_json::to_value(self).expect("water serialises"))
    }
}
