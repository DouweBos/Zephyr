//! A ride in progress, written every 10 s so a crash or quit doesn't lose it. Ported from the app's
//! `Ride/RideCheckpoint.swift` (its logic stays in the app): the sim's part of it, with the event and pace partner by id
//! since their types belong to the group ride.

use super::activity::GearChange;
use super::compliance::ComplianceTracker;
use super::player::WorkoutPlayer;
use super::recorder::RideRecorder;
use super::steps::WorkoutStep;
use crate::surface::Traversal;
use crate::trainer::{TrainerFeel, VirtualGears};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkoutCheckpoint {
    /// Unix seconds.
    pub saved_at: f64,
    pub name: String,
    pub route_id: String,
    /// A free ride's road so far; nil on a named route.
    pub free_ride: Option<Vec<Traversal>>,
    pub start_m: f64,
    pub distance: f64,
    pub climbed: f64,
    pub ftp: f64,
    pub recorder: RideRecorder,
    /// The workout under way (its expanded steps), its catalog id, and where it was laid along the route.
    pub workout_id: Option<String>,
    pub workout_steps: Option<Vec<WorkoutStep>>,
    pub workout_start_sec: Option<i64>,
    pub workout_end_sec: Option<i64>,
    pub workout_start_m: Option<f64>,
    pub player: Option<WorkoutPlayer>,
    pub tracker: ComplianceTracker,
    pub lap_marks: Vec<i64>,
    pub gears: VirtualGears,
    pub gear_changes: Vec<GearChange>,
    pub feel: TrainerFeel,
    pub uses_power_meter: bool,
    /// The pace partner's id (`PacePartner.id`) and the event's id, when the ride had them.
    pub partner_id: Option<String>,
    pub event_id: Option<String>,
    pub event_laps_marked: i64,
    pub event_finished_sec: Option<i64>,
    pub event_left_sec: Option<i64>,
    pub rival_ids: Vec<i64>,
    pub group_time: f64,
}

impl WorkoutCheckpoint {
    /// "Interval 3 of 9" for the unfinished-ride card, while a workout is under way.
    pub fn step_summary(&self) -> Option<String> {
        let player = self.player.as_ref()?;
        let index = player.current_index()?;
        if player.is_finished() {
            return None;
        }
        Some(format!("Interval {} of {}", index + 1, player.intervals.len()))
    }
}
