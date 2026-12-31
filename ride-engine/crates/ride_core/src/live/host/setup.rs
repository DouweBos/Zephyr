//! What a ride starts from, as the app sends it: the route as data, who rides, the workout's expanded steps, the
//! pacer to start with, the time of day, an event, the trainer feel, the landmarks a scenic still can frame and a checkpoint to resume.

use serde::Deserialize;
use serde_json::Value;
use sim::events::{EventKind, Finish, RideEvent};
use sim::ride::{RideSetup, RideWorkout};
use sim::trainer::TrainerFeel;
use sim::workout::WorkoutStep;

use super::checkpoint::Checkpoint;
use super::gallery::Scenic;

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkoutJson {
    pub id: String,
    pub name: String,
    pub steps: Vec<WorkoutStep>,
    #[serde(default)]
    pub ends_on_failure: bool,
    #[serde(rename = "plannedTSS", default)]
    pub planned_tss: Option<f64>,
    #[serde(rename = "sessionID", default)]
    pub session_id: Option<String>,
}

impl WorkoutJson {
    pub fn ride_workout(&self) -> RideWorkout {
        RideWorkout {
            id: self.id.clone(),
            name: self.name.clone(),
            steps: self.steps.clone(),
            ends_on_failure: self.ends_on_failure,
            planned_tss: self.planned_tss,
            session_id: self.session_id.clone(),
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Setup {
    /// ride_core's route format (`route_json`), as the app's route encodes.
    pub route: Value,
    #[serde(default)]
    pub start_m: f64,
    pub ftp: f64,
    pub kg: f64,
    #[serde(rename = "thresholdHR")]
    pub threshold_hr: f64,
    /// Whole days since 2001-01-01 UTC, which seeds the field.
    pub day: i64,
    #[serde(default)]
    pub workout: Option<WorkoutJson>,
    /// The pacer whose group you start in (`world_riders::PACERS`' ids); the route must be theirs.
    #[serde(default)]
    pub pacer: Option<i64>,
    /// Seconds since midnight UTC, which places the world's riders; the wall clock's when absent.
    #[serde(default)]
    pub second_of_day: Option<f64>,
    /// The world's riders ride round you (`world_riders::routes`), in any ride but an event's.
    #[serde(default)]
    pub world_riders: bool,
    #[serde(default)]
    pub event: Option<Value>,
    /// A group workout's template: indoor minutes and intensity factor.
    #[serde(default)]
    pub event_workout: Option<(i64, f64)>,
    #[serde(rename = "eventSessionID", default)]
    pub event_session_id: Option<String>,
    #[serde(default)]
    pub feel: Option<TrainerFeel>,
    #[serde(default)]
    pub scenery: Vec<Scenic>,
    /// The world is already in (a ride with no world to wait for).
    #[serde(default = "yes")]
    pub world_ready: bool,
    /// Pedalling doesn't start the ride; only a start does (tests).
    #[serde(default)]
    pub waits_for_start: bool,
    /// The indoor ride with no road: off ERG the trainer is released, and the ride ends with its workout.
    #[serde(default)]
    pub indoor: bool,
    #[serde(default)]
    pub restore: Option<Box<Checkpoint>>,
    /// The Garage frame and wheels' drag and mass, as the server's shop gives them; the standard bike when absent.
    #[serde(default)]
    pub bike: Option<sim::physics::Bike>,
}

fn yes() -> bool {
    true
}

/// An event as the app encodes its `RideEvent`.
pub fn event(v: &Value) -> Result<RideEvent, String> {
    let text = |k: &str| v[k].as_str().map(str::to_string).ok_or_else(|| format!("event without {k}"));
    let kind: EventKind = serde_json::from_value(v["kind"].clone()).map_err(|e| format!("event kind: {e}"))?;
    let band = v.get("band").and_then(Value::as_array).and_then(|b| Some((b.first()?.as_f64()?, b.get(1)?.as_f64()?)));
    Ok(RideEvent {
        id: text("id")?,
        kind,
        name: text("name")?,
        start: v["start"].as_f64().unwrap_or(0.0),
        route_id: text("routeID")?,
        laps: v["laps"].as_i64().unwrap_or(1),
        band,
        workout_id: v["workoutID"].as_str().map(Into::into),
        field_size: v["fieldSize"].as_i64().unwrap_or(0),
        session_id: None,
        finish: v.get("finish").and_then(|f| serde_json::from_value::<Finish>(f.clone()).ok()),
    })
}

impl Setup {
    pub fn route(&self) -> Result<sim::route::Route, String> {
        crate::route_json::route_from_json(&self.route.to_string())
    }

    pub fn ride_setup(&self) -> Result<RideSetup, String> {
        let event = self.event.as_ref().map(event).transpose()?;
        Ok(RideSetup {
            route: self.route()?,
            start_m: self.start_m,
            ftp: self.ftp,
            kg: self.kg,
            threshold_hr: self.threshold_hr,
            day: self.day,
            workout: self.workout.as_ref().map(WorkoutJson::ride_workout),
            pacer: self.pacer,
            second_of_day: self.second_of_day.unwrap_or_else(now_second_of_day),
            event: event.map(|e| (e, self.event_workout)),
            event_session_id: self.event_session_id.clone(),
            feel: self.feel.unwrap_or_default(),
        })
    }
}

/// Seconds since midnight UTC by the wall clock (noon where there's none).
fn now_second_of_day() -> f64 {
    #[cfg(not(target_arch = "wasm32"))]
    if let Ok(d) = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH) {
        return d.as_secs_f64() % 86_400.0;
    }
    43_200.0
}
