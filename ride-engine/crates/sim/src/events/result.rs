//! How an event went, saved on its activity (ZephyrKit `Events/EventResult.swift`), and the points over each line.

use super::{EventKind, RaceCategory};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResultRow {
    pub place: i64,
    pub name: String,
    pub category: Option<RaceCategory>,
    pub seconds: Option<f64>,
    pub sprint_points: i64,
    pub kom_points: i64,
    pub is_you: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Jersey {
    Sprint,
    Kom,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RivalOutcome {
    pub name: String,
    pub place: Option<i64>,
    pub beaten: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EventResult {
    #[serde(rename = "eventID")]
    pub event_id: String,
    pub kind: EventKind,
    pub name: String,
    pub place: Option<i64>,
    pub field_size: i64,
    pub category: Option<RaceCategory>,
    pub category_place: Option<i64>,
    pub category_size: Option<i64>,
    pub seconds: Option<f64>,
    pub gap_seconds: Option<f64>,
    pub sprint_points: i64,
    pub kom_points: i64,
    pub rows: Vec<ResultRow>,
    pub jerseys: Option<Vec<Jersey>>,
    pub rivals: Option<Vec<RivalOutcome>>,
    pub left_after_seconds: Option<f64>,
    pub sticky_bottles: Option<i64>,
}

impl EventResult {
    pub fn new(event_id: &str, kind: EventKind, name: &str, place: Option<i64>, field_size: i64) -> Self {
        Self {
            event_id: event_id.into(),
            kind,
            name: name.into(),
            place,
            field_size,
            category: None,
            category_place: None,
            category_size: None,
            seconds: None,
            gap_seconds: None,
            sprint_points: 0,
            kom_points: 0,
            rows: vec![],
            jerseys: None,
            rivals: None,
            left_after_seconds: None,
            sticky_bottles: None,
        }
    }

    /// Your place overall, or in your category when it's better.
    pub fn best_place(&self) -> Option<i64> {
        self.place.map(|p| p.min(self.category_place.unwrap_or(p)))
    }
}

/// Points over each sprint and KOM line to the first six riders across.
pub const LINE_POINTS: [i64; 6] = [10, 8, 6, 4, 2, 1];

pub fn points_for_place(place: usize) -> i64 {
    if (1..=LINE_POINTS.len()).contains(&place) { LINE_POINTS[place - 1] } else { 0 }
}
