//! Riders who hold one W/kg on any road: the world's pacers (`world_riders`) and an event's group ride leader, with
//! the target a steady session's pacer is picked for (ZephyrKit `Ride/PacePartner.swift`).

use crate::workout::WorkoutStep;
use serde::{Deserialize, Serialize};

/// Pacers and leaders all weigh this, so their watts read as their W/kg.
pub const KG: f64 = 72.0;
/// How far apart a steady session's work steps may sit and still be one pace.
pub const STEADY_BAND: f64 = 0.10;

/// A workout category as far as pacers care: recovery and endurance rides can be ridden in a pacer's group.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SteadyCategory {
    Recovery,
    Endurance,
    Other,
}

pub fn rounded(wkg: f64) -> f64 {
    (wkg * 10.0).round() / 10.0
}

/// A steady recovery or endurance session's target W/kg from its indoor steps, to a tenth: its work's
/// duration-weighted target, when no step is all out and the work sits within 10% of FTP of one target.
pub fn steady_target(category: SteadyCategory, steps: &[WorkoutStep], ftp: f64, kg: f64) -> Option<f64> {
    if category == SteadyCategory::Other {
        return None;
    }
    let work: Vec<&WorkoutStep> = steps.iter().filter(|s| !s.is_ramp()).collect();
    if work.is_empty() || steps.iter().any(|s| s.all_out) {
        return None;
    }
    let target = |s: &WorkoutStep| (s.power_low + s.power_high) / 2.0;
    let low = work.iter().map(|s| target(s)).reduce(f64::min)?;
    let high = work.iter().map(|s| target(s)).reduce(f64::max)?;
    if high - low > STEADY_BAND {
        return None;
    }
    let seconds = work.iter().fold(0.0, |t, s| t + s.duration_sec as f64);
    let share = work.iter().fold(0.0, |t, s| t + target(s) * s.duration_sec as f64) / seconds.max(1.0);
    Some(rounded(ftp * share / kg))
}

/// Power for a stretch of road: a touch more up the steep, easing down descents and coasting from −12.5%.
pub fn shape(grade: f64) -> f64 {
    if grade >= 0.0 { 1.0 + 0.08f64.min(grade * 1.5) } else { (1.0 + grade * 8.0).max(0.0) }
}

/// Where an event's group ride leader is for the HUD.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PacePartnerStatus {
    pub name: String,
    pub watts_per_kg: f64,
    pub gap_seconds: f64,
    pub is_waiting: bool,
}

impl PacePartnerStatus {
    /// Within a couple of seconds of the leader: riding in their group.
    pub fn is_with(&self) -> bool {
        self.gap_seconds.abs() <= 2.5
    }
}
