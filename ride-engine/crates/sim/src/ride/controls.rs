//! The rider's controls mid-ride (`ZephyrRideSession`, `+Workouts`, `+Feel`, `+Partner`, `+Event`): starting or dropping a
//! workout, laps, pause, ERG, intensity, shifting, the pace partner and the sticky bottle. Each tells the trainer at once.

use super::{Phase, RideSession, RideWorkout, WorkoutPart};
use crate::partner::{Pace, PacePartner};
use crate::trainer::TrainerFeel;
use crate::workout::{ComplianceTracker, TrainerHandover, WorkoutPlayer};

impl RideSession {
    pub fn is_riding_workout(&self) -> bool {
        self.player.as_ref().is_some_and(|p| !p.is_finished())
    }

    /// A workout started part-way through a ride: a lap, the trainer eased across, and the plan judges this part.
    pub fn start_workout(&mut self, workout: RideWorkout) {
        if self.phase == Phase::Finished || self.is_riding_workout() {
            return;
        }
        let at = self.recorder.seconds();
        if self.phase == Phase::Riding && at > 0 {
            self.lap_marks.push(at);
        }
        self.hand_over();
        self.player = Some(WorkoutPlayer::new(&workout.steps, self.ftp, workout.ends_on_failure));
        self.workout_part = Some(WorkoutPart { workout, start_sec: at, end_sec: None });
        self.tracker = ComplianceTracker::new();
        self.group.rides_your_workout = self.group.pace_partner().is_none();
        self.push_trainer();
    }

    pub fn drop_workout(&mut self) {
        if !self.is_riding_workout() {
            return;
        }
        let at = self.recorder.seconds();
        if at > 0 {
            self.lap_marks.push(at);
        }
        self.hand_over();
        if let Some(part) = self.workout_part.as_mut() {
            part.end_sec = Some(at);
        }
        self.player = None;
        self.group.rides_your_workout = false;
        self.push_trainer();
    }

    pub fn mark_lap(&mut self) {
        let at = self.recorder.seconds();
        if self.phase != Phase::Riding || at == 0 || self.lap_marks.last() == Some(&at) {
            return;
        }
        self.lap_marks.push(at);
    }

    pub fn toggle_pause(&mut self) {
        if self.phase != Phase::Riding {
            return;
        }
        self.is_paused = !self.is_paused;
        if let Some(p) = self.player.as_mut() {
            p.toggle_pause();
        }
        if self.is_paused {
            self.speed = 0.0;
        }
        self.push_trainer();
    }

    pub fn toggle_erg(&mut self) {
        self.hand_over();
        if let Some(p) = self.player.as_mut() {
            p.toggle_erg();
        }
        self.push_trainer();
    }

    /// Eases the trainer from what you're riding now to its next target instead of stepping.
    pub fn hand_over(&mut self) {
        if self.phase != Phase::Riding {
            return;
        }
        let from = self.display_power.map(|w| w as f64).unwrap_or(self.metrics.power.unwrap_or(0.0).trunc());
        self.handover = Some(TrainerHandover::new(from));
    }

    pub fn adjust_intensity(&mut self, up: bool) {
        if let Some(p) = self.player.as_mut() {
            p.adjust_intensity(if up { 0.05 } else { -0.05 });
        }
        self.push_trainer();
    }

    pub fn skip_interval(&mut self) {
        if let Some(p) = self.player.as_mut() {
            p.skip_interval();
        }
        self.push_trainer();
    }

    pub fn extend_interval(&mut self) {
        if let Some(p) = self.player.as_mut() {
            p.extend_interval(WorkoutPlayer::EXTEND_SECONDS);
        }
        self.push_trainer();
    }

    pub fn set_feel(&mut self, feel: TrainerFeel) {
        self.feel = feel;
        self.push_trainer();
    }

    /// A virtual gear up or down; only on the road with virtual shifting on. Returns whether the gear changed.
    pub fn shift(&mut self, up: bool) -> bool {
        if !self.can_shift() {
            return false;
        }
        let before = self.gears.gear;
        self.gears.shift(if up { 1 } else { -1 });
        if self.gears.gear == before {
            return false;
        }
        self.push_trainer();
        true
    }

    pub fn can_change_partner(&self) -> bool {
        self.phase != Phase::Finished && !self.partner_is_session_target
    }

    pub fn change_partner(&mut self, pace: Pace) {
        if !self.can_change_partner() {
            return;
        }
        let Some(partner) = PacePartner::partners(self.ftp, self.kg).into_iter().find(|p| p.pace == pace) else {
            return;
        };
        self.group.change_partner(&partner);
        self.partner = self.group.partner_status();
        self.standings = self.group.standings(8);
    }

    /// Takes the sticky bottle back to a group ride's tail, when it's ready.
    pub fn take_bottle(&mut self) -> bool {
        self.phase == Phase::Riding && self.group.take_bottle()
    }

    pub fn toggle_rival(&mut self, id: i64) {
        self.group.toggle_rival(id);
        self.standings = self.group.standings(8);
    }
}
