//! The workout player (ZephyrKit `Trainer/WorkoutPlayer.swift`): where in the workout the ride is, ERG on or off,
//! intensity, skips and the ERG-spiral guard. Time moves only through `advance`, once a ride second.

use super::steps::{StepKind, WorkoutCue, WorkoutStep};
use serde::{Deserialize, Serialize};

/// ERG holds an interval this short or shorter: power match pauses through it (`PowerMatch.shortIntervalS`).
pub const POWER_MATCH_SHORT_INTERVAL_S: i64 = 30;

/// One interval with absolute targets for the rider's FTP.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolvedInterval {
    pub index: i64,
    pub start_sec: i64,
    pub duration_sec: i64,
    pub kind: StepKind,
    pub low_watts: f64,
    pub high_watts: f64,
    pub cadence: Option<i64>,
    pub all_out: bool,
    pub free_ride: bool,
    pub max_sustainable: bool,
    pub cues: Vec<WorkoutCue>,
}

impl ResolvedInterval {
    pub fn end_sec(&self) -> i64 {
        self.start_sec + self.duration_sec
    }

    /// ERG target `offset` seconds in: ramps climb, everything else holds the middle.
    pub fn target(&self, offset: i64) -> f64 {
        let ramps = matches!(self.kind, StepKind::Warmup | StepKind::Cooldown | StepKind::Ramp);
        if !ramps || self.duration_sec <= 0 {
            return (self.low_watts + self.high_watts) / 2.0;
        }
        let progress = offset.max(0).min(self.duration_sec) as f64 / self.duration_sec as f64;
        self.low_watts + (self.high_watts - self.low_watts) * progress
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ErgStatus {
    Holding,
    Paused,
    Off,
    AllOut,
    FreeRide,
    MaxSustainable,
    Eased,
}

/// Serde field names follow Swift's Codable, so the state reads the same in a checkpoint.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkoutPlayer {
    pub intervals: Vec<ResolvedInterval>,
    pub elapsed: i64,
    /// Seconds of workout time; skipping jumps it ahead without adding ride time.
    pub position: i64,
    pub is_erg_paused: bool,
    pub is_paused: bool,
    /// 1.0 as planned; ±0.05 a tap.
    pub intensity: f64,
    /// A ramp test ends when the rider can't hold the step.
    pub ends_on_failure: bool,
    pub ended_on_failure: bool,
    low_power_sec: i64,
    low_cadence_sec: i64,
    /// ERG eased off because cadence collapsed under a held target.
    pub is_erg_eased: bool,
    spiral_sec: i64,
    spin_sec: i64,
}

impl WorkoutPlayer {
    pub const SPIRAL_CADENCE: f64 = 45.0;
    pub const SPIRAL_SECONDS: i64 = 3;
    pub const RECOVER_CADENCE: f64 = 65.0;
    pub const RECOVER_SECONDS: i64 = 2;
    pub const RECOVER_MARGIN: f64 = 5.0;
    pub const CUE_SECONDS: i64 = 10;
    pub const EXTEND_SECONDS: i64 = 60;

    /// Plays `steps` (the backend's indoor expansion) at `ftp`; `ends_on_failure` for a ramp test.
    pub fn new(steps: &[WorkoutStep], ftp: f64, ends_on_failure: bool) -> Self {
        let mut start = 0;
        let intervals = steps
            .iter()
            .enumerate()
            .map(|(index, step)| {
                let interval = ResolvedInterval {
                    index: index as i64,
                    start_sec: start,
                    duration_sec: step.duration_sec,
                    kind: step.kind,
                    low_watts: step.power_low * ftp,
                    high_watts: step.power_high * ftp,
                    cadence: step.cadence,
                    all_out: step.all_out,
                    free_ride: step.free_ride,
                    max_sustainable: step.max_sustainable,
                    cues: step.cues.clone(),
                };
                start += step.duration_sec;
                interval
            })
            .collect();
        Self {
            intervals,
            elapsed: 0,
            position: 0,
            is_erg_paused: false,
            is_paused: false,
            intensity: 1.0,
            ends_on_failure,
            ended_on_failure: false,
            low_power_sec: 0,
            low_cadence_sec: 0,
            is_erg_eased: false,
            spiral_sec: 0,
            spin_sec: 0,
        }
    }

    /// The cadence that brings ERG back: 65 rpm, or just under the step's own when it asks for less.
    pub fn resume_cadence(&self) -> f64 {
        match self.current().and_then(|c| c.cadence) {
            Some(prescribed) => Self::RECOVER_CADENCE.min(prescribed as f64 - Self::RECOVER_MARGIN),
            None => Self::RECOVER_CADENCE,
        }
    }

    /// The last second's power and cadence: guards the ERG spiral, and ends a ramp test once the rider cracks.
    pub fn observe(&mut self, power: Option<f64>, cadence: Option<f64>) {
        self.guard_spiral(cadence);
        if !self.ends_on_failure || self.ended_on_failure || self.is_paused {
            return;
        }
        let Some(current) = self.current() else { return };
        if current.kind != StepKind::Interval {
            return;
        }
        let Some(target) = self.target_watts() else { return };
        self.low_power_sec = if power.unwrap_or(0.0) < target as f64 * 0.85 { self.low_power_sec + 1 } else { 0 };
        self.low_cadence_sec = if cadence.unwrap_or(0.0) < 50.0 { self.low_cadence_sec + 1 } else { 0 };
        if self.low_power_sec < 15 && self.low_cadence_sec < 10 {
            return;
        }
        self.ended_on_failure = true;
        if let Some(cooldown) = self.intervals.iter().rev().find(|i| i.kind == StepKind::Cooldown) {
            self.position = self.position.max(cooldown.start_sec);
        }
    }

    pub fn total_sec(&self) -> i64 {
        self.intervals.last().map(|i| i.end_sec()).unwrap_or(0)
    }

    pub fn is_finished(&self) -> bool {
        self.position >= self.total_sec()
    }

    pub fn current_index(&self) -> Option<usize> {
        self.intervals.iter().position(|i| self.position < i.end_sec())
    }

    pub fn current(&self) -> Option<&ResolvedInterval> {
        self.current_index().map(|k| &self.intervals[k])
    }

    pub fn next(&self) -> Option<&ResolvedInterval> {
        self.current_index().and_then(|k| self.intervals.get(k + 1))
    }

    pub fn time_left_in_interval(&self) -> i64 {
        self.current().map(|c| c.end_sec() - self.position).unwrap_or(0)
    }

    pub fn time_left(&self) -> i64 {
        (self.total_sec() - self.position).max(0)
    }

    fn scaled_now(&self, current: &ResolvedInterval) -> i64 {
        (current.target(self.position - current.start_sec) * self.intensity).round() as i64
    }

    /// The target now, scaled by intensity; nil on a step that releases the trainer.
    pub fn target_watts(&self) -> Option<i64> {
        let current = self.current()?;
        if current.all_out || current.free_ride || current.max_sustainable {
            return None;
        }
        Some(self.scaled_now(current))
    }

    /// On a maximal sustainable rep, the watts the plan expects, as a guide.
    pub fn guide_watts(&self) -> Option<i64> {
        let current = self.current()?;
        current.max_sustainable.then(|| self.scaled_now(current))
    }

    /// The latest cue the current interval has reached, for `CUE_SECONDS` after it.
    pub fn cue(&self) -> Option<&str> {
        let current = self.current()?;
        let offset = self.position - current.start_sec;
        current
            .cues
            .iter()
            .rev()
            .find(|c| c.offset_sec <= offset && offset < c.offset_sec + Self::CUE_SECONDS)
            .map(|c| c.text.as_str())
    }

    /// What ERG holds: the target, or nil while paused, off, on a released step or eased.
    pub fn erg_watts(&self) -> Option<i64> {
        if self.is_paused || self.is_erg_paused || self.is_erg_eased {
            return None;
        }
        self.target_watts()
    }

    pub fn pauses_power_match(&self) -> bool {
        match (self.erg_watts(), self.current()) {
            (Some(_), Some(current)) => current.duration_sec <= POWER_MATCH_SHORT_INTERVAL_S,
            _ => false,
        }
    }

    pub fn erg_status(&self) -> ErgStatus {
        let current = self.current();
        if self.is_paused {
            ErgStatus::Paused
        } else if current.is_some_and(|c| c.all_out) {
            ErgStatus::AllOut
        } else if current.is_some_and(|c| c.free_ride) {
            ErgStatus::FreeRide
        } else if current.is_some_and(|c| c.max_sustainable) {
            ErgStatus::MaxSustainable
        } else if self.is_erg_paused {
            ErgStatus::Off
        } else if self.is_erg_eased {
            ErgStatus::Eased
        } else {
            ErgStatus::Holding
        }
    }

    /// A ramp test is ridden into failure on purpose, so it's never eased.
    fn guard_spiral(&mut self, cadence: Option<f64>) {
        let Some(cadence) = cadence else { return };
        if self.ends_on_failure || self.is_paused {
            return;
        }
        if self.is_erg_eased {
            self.spin_sec = if cadence >= self.resume_cadence() { self.spin_sec + 1 } else { 0 };
            if self.spin_sec >= Self::RECOVER_SECONDS {
                self.is_erg_eased = false;
                self.spin_sec = 0;
            }
        } else if !self.is_erg_paused && self.target_watts().is_some() {
            self.spiral_sec = if cadence < Self::SPIRAL_CADENCE { self.spiral_sec + 1 } else { 0 };
            if self.spiral_sec >= Self::SPIRAL_SECONDS {
                self.is_erg_eased = true;
                self.spiral_sec = 0;
            }
        } else {
            self.spiral_sec = 0;
        }
    }

    pub fn next_target_watts(&self) -> Option<i64> {
        self.next().map(|n| (n.target(0) * self.intensity).round() as i64)
    }

    /// The watts asked for now: the target, or an all-out step's expected effort; a free ride asks nothing.
    pub fn asked_watts(&self) -> Option<f64> {
        let current = self.current()?;
        if current.free_ride {
            return None;
        }
        if let Some(t) = self.target_watts() {
            return Some(t as f64);
        }
        Some(current.target(self.position - current.start_sec) * self.intensity)
    }

    pub fn advance(&mut self, seconds: i64) {
        if self.is_paused || self.is_finished() {
            return;
        }
        self.elapsed += seconds;
        self.position = (self.position + seconds).min(self.total_sec());
    }

    pub fn skip_interval(&mut self) {
        if let Some(end) = self.current().map(|c| c.end_sec()) {
            self.position = end;
        }
    }

    /// Holds the current interval `seconds` longer, the rest moving back with it.
    pub fn extend_interval(&mut self, seconds: i64) {
        let Some(index) = self.current_index() else { return };
        if seconds <= 0 {
            return;
        }
        let index = index as i64;
        for interval in self.intervals.iter_mut().filter(|i| i.index >= index) {
            if interval.index > index {
                interval.start_sec += seconds;
            } else {
                interval.duration_sec += seconds;
            }
        }
    }

    pub fn toggle_pause(&mut self) {
        self.is_paused = !self.is_paused;
    }

    pub fn toggle_erg(&mut self) {
        self.is_erg_paused = !self.is_erg_paused;
        self.is_erg_eased = false;
    }

    pub fn adjust_intensity(&mut self, delta: f64) {
        self.intensity = (((self.intensity + delta) * 100.0).round() / 100.0).max(0.7).min(1.3);
    }
}
