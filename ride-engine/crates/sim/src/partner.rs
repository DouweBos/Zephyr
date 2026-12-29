//! Pace partners (ZephyrKit `Ride/PacePartner.swift`): riders holding one W/kg on any road, picked from the rider's zones
//! or set to a steady session's target.

use crate::workout::WorkoutStep;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Pace {
    Recovery,
    Endurance,
    Tempo,
    SweetSpot,
}

impl Pace {
    pub const ALL: [Pace; 4] = [Self::Recovery, Self::Endurance, Self::Tempo, Self::SweetSpot];

    /// Share of FTP held, clear of each Coggan zone's edges.
    pub fn share(self) -> f64 {
        match self {
            Self::Recovery => 0.50,
            Self::Endurance => 0.68,
            Self::Tempo => 0.83,
            Self::SweetSpot => 0.90,
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            Self::Recovery => "Wren Calloway",
            Self::Endurance => "Ansel Hart",
            Self::Tempo => "Marit Dahl",
            Self::SweetSpot => "Oren Vale",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PacePartner {
    pub name: String,
    pub watts_per_kg: f64,
    pub pace: Pace,
    #[serde(default)]
    pub is_workout_target: bool,
}

/// A workout category as far as pace partners care: recovery and endurance rides get a partner at their target.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SteadyCategory {
    Recovery,
    Endurance,
    Other,
}

impl PacePartner {
    /// How far apart a steady session's work steps may sit and still be one pace.
    pub const STEADY_BAND: f64 = 0.10;
    /// Partners all weigh this, so their watts read as their W/kg.
    pub const KG: f64 = 72.0;

    pub fn new(pace: Pace, watts_per_kg: f64) -> Self {
        Self { name: pace.name().into(), watts_per_kg, pace, is_workout_target: false }
    }

    pub fn rounded(wkg: f64) -> f64 {
        (wkg * 10.0).round() / 10.0
    }

    /// One partner per pace at the rider's FTP and weight, to a tenth of a W/kg.
    pub fn partners(ftp: f64, kg: f64) -> Vec<PacePartner> {
        Pace::ALL.iter().map(|&p| Self::new(p, Self::rounded(ftp * p.share() / kg))).collect()
    }

    /// A partner at a steady recovery or endurance session's target, from its indoor steps.
    pub fn for_workout(category: SteadyCategory, steps: &[WorkoutStep], ftp: f64, kg: f64) -> Option<PacePartner> {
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
        if high - low > Self::STEADY_BAND {
            return None;
        }
        let seconds = work.iter().fold(0.0, |t, s| t + s.duration_sec as f64);
        let share = work.iter().fold(0.0, |t, s| t + target(s) * s.duration_sec as f64) / seconds.max(1.0);
        let pace = if category == SteadyCategory::Recovery { Pace::Recovery } else { Pace::Endurance };
        Some(PacePartner { name: pace.name().into(), watts_per_kg: Self::rounded(ftp * share / kg), pace, is_workout_target: true })
    }

    /// Power for a stretch of road: a touch more up the steep, easing down descents and coasting from −12.5%.
    pub fn shape(grade: f64) -> f64 {
        if grade >= 0.0 { 1.0 + 0.08f64.min(grade * 1.5) } else { (1.0 + grade * 8.0).max(0.0) }
    }
}

/// Where the pace partner is for the HUD.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PacePartnerStatus {
    pub name: String,
    pub watts_per_kg: f64,
    pub gap_seconds: f64,
    pub is_waiting: bool,
    pub pace: Option<Pace>,
}

impl PacePartnerStatus {
    /// Within a couple of seconds of the partner: riding in their group.
    pub fn is_with(&self) -> bool {
        self.gap_seconds.abs() <= 2.5
    }
}
