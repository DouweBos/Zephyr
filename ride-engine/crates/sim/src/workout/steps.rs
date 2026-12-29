//! A workout's steps as the player plays them: the catalog's `WorkoutStep` (ZephyrKit `Models/Workout.swift`, the
//! TypeScript engine's `WorkoutStep` in `engine/src/core/models.ts`). The backend expands a template for the ride
//! (`stepsFor(template, "indoor")`) and the engine takes that JSON as it is.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum StepKind {
    Warmup,
    Steady,
    Interval,
    Recovery,
    Cooldown,
    /// A ramp in the body of the workout; it counts as work, unlike a warm-up or cool-down.
    Ramp,
}

/// A line of text shown `offset_sec` into a step.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkoutCue {
    #[serde(default)]
    pub offset_sec: i64,
    pub text: String,
}

/// One block of a workout; power is a fraction of FTP.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkoutStep {
    pub kind: StepKind,
    pub duration_sec: i64,
    pub power_low: f64,
    pub power_high: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cadence: Option<i64>,
    #[serde(default)]
    pub all_out: bool,
    #[serde(default)]
    pub free_ride: bool,
    #[serde(default)]
    pub max_sustainable: bool,
    #[serde(default)]
    pub cues: Vec<WorkoutCue>,
}

impl WorkoutStep {
    pub fn releases_trainer(&self) -> bool {
        self.all_out || self.free_ride || self.max_sustainable
    }

    pub fn is_ramp(&self) -> bool {
        matches!(self.kind, StepKind::Warmup | StepKind::Cooldown | StepKind::Ramp)
    }
}
