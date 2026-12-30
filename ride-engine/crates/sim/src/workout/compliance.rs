//! How closely a ride followed its workout (ZephyrKit `Trainer/WorkoutCompliance.swift`): each second's power against
//! the interval it was ridden in, so skips and intensity changes are judged as ridden.

use super::player::{ResolvedInterval, WorkoutPlayer};
use super::steps::StepKind;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ComplianceInterval {
    pub index: i64,
    pub seconds: i64,
    pub average_watts: f64,
    pub target_watts: f64,
    pub all_out: bool,
}

impl ComplianceInterval {
    pub fn ratio(&self) -> f64 {
        if self.target_watts > 0.0 { self.average_watts / self.target_watts } else { 0.0 }
    }

    /// Within 10% of the target; an all-out step only needs the band's lower edge.
    pub fn is_hit(&self) -> bool {
        let r = self.ratio();
        if self.all_out { r >= BAND.0 } else { (BAND.0..=BAND.1).contains(&r) }
    }

    pub fn score(&self) -> f64 {
        let r = self.ratio();
        if r <= 0.0 {
            return 0.0;
        }
        if self.all_out { (r / BAND.0).min(1.0) } else { r.min(1.0 / r) }
    }
}

/// An interval is hit when its average lands within 10% of its target.
pub const BAND: (f64, f64) = (0.9, 1.1);
/// Load within 80–120% of plan reads as done as planned.
pub const LOAD_BAND: (f64, f64) = (0.8, 1.2);
/// Intervals cut shorter than this by a skip don't count.
pub const MINIMUM_SEC: i64 = 30;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkoutCompliance {
    pub intervals: Vec<ComplianceInterval>,
    pub load_ratio: Option<f64>,
    pub planned_tss: Option<f64>,
    pub actual_tss: Option<f64>,
    /// Seconds in each power zone (1–7), as the caller worked them out.
    pub time_in_zone: BTreeMap<i64, i64>,
}

impl WorkoutCompliance {
    /// Each work interval's score weighted by its seconds; nil without work intervals.
    pub fn score(&self) -> Option<f64> {
        let seconds: i64 = self.intervals.iter().map(|i| i.seconds).sum();
        if seconds <= 0 {
            return None;
        }
        Some(self.intervals.iter().fold(0.0, |s, i| s + i.score() * i.seconds as f64) / seconds as f64)
    }

    pub fn hit(&self) -> usize {
        self.intervals.iter().filter(|i| i.is_hit()).count()
    }

    pub fn is_load_as_planned(&self) -> bool {
        self.load_ratio.is_none_or(|r| (LOAD_BAND.0..=LOAD_BAND.1).contains(&r))
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Entry {
    seconds: i64,
    power: f64,
    target: f64,
    counts: bool,
    all_out: bool,
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct ComplianceTracker {
    entries: BTreeMap<i64, Entry>,
}

impl ComplianceTracker {
    pub fn new() -> Self {
        Self::default()
    }

    /// One second at `power` in `interval`, whose target (or expected all-out effort) was `target` watts.
    pub fn record(&mut self, power: Option<f64>, interval: Option<&ResolvedInterval>, target: Option<f64>) {
        let (Some(interval), Some(target)) = (interval, target) else { return };
        let counts = matches!(interval.kind, StepKind::Interval | StepKind::Steady | StepKind::Ramp) && !interval.free_ride;
        let entry = self.entries.entry(interval.index).or_insert(Entry {
            seconds: 0,
            power: 0.0,
            target: 0.0,
            counts,
            all_out: interval.all_out,
        });
        entry.seconds += 1;
        entry.power += power.unwrap_or(0.0);
        entry.target += target;
    }

    /// The player's second as the ride records it: its interval and the watts it asked.
    pub fn record_player(&mut self, power: Option<f64>, player: &WorkoutPlayer) {
        self.record(power, player.current(), player.asked_watts());
    }

    pub fn average_watts(&self, index: i64) -> Option<f64> {
        self.entries.get(&index).filter(|e| e.seconds > 0).map(|e| e.power / e.seconds as f64)
    }

    pub fn compliance(
        &self,
        actual_tss: Option<f64>,
        planned_tss: Option<f64>,
        time_in_zone: BTreeMap<i64, i64>,
    ) -> WorkoutCompliance {
        let intervals = self
            .entries
            .iter()
            .filter(|(_, e)| e.counts && e.seconds >= MINIMUM_SEC)
            .map(|(&index, e)| ComplianceInterval {
                index,
                seconds: e.seconds,
                average_watts: e.power / e.seconds as f64,
                target_watts: e.target / e.seconds as f64,
                all_out: e.all_out,
            })
            .collect();
        let load_ratio = match (actual_tss, planned_tss) {
            (Some(a), Some(p)) if p > 0.0 => Some(a / p),
            _ => None,
        };
        WorkoutCompliance { intervals, load_ratio, planned_tss, actual_tss, time_in_zone }
    }
}
