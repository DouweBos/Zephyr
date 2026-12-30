//! `routes.json`: the route library, each route's stops through the road graph. The engine builds each route's line
//! from the roads between its stops, so riders ride what's drawn.

use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RouteEntry {
    pub id: String,
    pub name: String,
    /// `flats`, `coast`, `hills`, `alpine` or `classic`.
    pub style: String,
    /// Junction ids in riding order; a loop ends where it starts. A classic climb's names its island.
    pub stops: Vec<String>,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoutesFile {
    pub routes: Vec<RouteEntry>,
}

impl RoutesFile {
    pub fn parse(text: &str) -> Result<Self, String> {
        serde_json::from_str(text).map_err(|e| format!("routes.json: {e}"))
    }
    pub fn to_text(&self) -> String {
        crate::json::pretty_rows(&serde_json::to_value(self).expect("routes serialise"))
    }
}
