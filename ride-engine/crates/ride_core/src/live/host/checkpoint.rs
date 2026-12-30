//! A ride written down as it goes and picked up again after the app closed (the app's `ZephyrRideSession+Checkpoint`):
//! the recording, the workout at its step, laps, gears, segments and the event, so a resumed ride saves as one ride
//! with a pause. The app keeps it beside what only it knows (the planned sessions, the devices, a free ride's road).

use serde::{Deserialize, Serialize};
use sim::segments::SegmentEffort;
use sim::trainer::{TrainerFeel, VirtualGears};
use sim::workout::{ComplianceTracker, GearChange, RideRecorder, WorkoutPlayer, WorkoutStep};

use super::RideHost;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkoutPartJson {
    pub id: String,
    pub name: String,
    pub steps: Vec<WorkoutStep>,
    pub ends_on_failure: bool,
    #[serde(rename = "plannedTSS")]
    pub planned_tss: Option<f64>,
    #[serde(rename = "sessionID")]
    pub session_id: Option<String>,
    pub start_sec: i64,
    pub end_sec: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Checkpoint {
    pub start_m: f64,
    pub distance: f64,
    pub climbed: f64,
    pub recorder: RideRecorder,
    pub workout: Option<WorkoutPartJson>,
    pub player: Option<WorkoutPlayer>,
    pub tracker: ComplianceTracker,
    pub lap_marks: Vec<i64>,
    pub gears: VirtualGears,
    pub gear_changes: Vec<GearChange>,
    pub feel: TrainerFeel,
    pub efforts: Vec<SegmentEffort>,
    pub event_laps_marked: usize,
    pub event_finished_sec: Option<i64>,
    pub event_left_sec: Option<i64>,
    #[serde(rename = "rivalIDs")]
    pub rival_ids: Vec<i64>,
    pub group_time: f64,
}

impl RideHost {
    pub fn checkpoint(&self) -> Checkpoint {
        let s = &self.session;
        Checkpoint {
            start_m: s.start_distance,
            distance: s.distance,
            climbed: s.climbed,
            recorder: s.recorder.clone(),
            workout: s.workout_part.as_ref().map(|p| WorkoutPartJson {
                id: p.workout.id.clone(),
                name: p.workout.name.clone(),
                steps: p.workout.steps.clone(),
                ends_on_failure: p.workout.ends_on_failure,
                planned_tss: p.workout.planned_tss,
                session_id: p.workout.session_id.clone(),
                start_sec: p.start_sec,
                end_sec: p.end_sec,
            }),
            player: s.player.clone(),
            tracker: s.tracker.clone(),
            lap_marks: s.lap_marks.clone(),
            gears: s.gears,
            gear_changes: s.gear_changes.clone(),
            feel: s.feel,
            efforts: s.segments.efforts.clone(),
            event_laps_marked: s.event_laps_marked,
            event_finished_sec: s.event_finished_sec,
            event_left_sec: s.event_left_sec,
            rival_ids: s.group.rival_ids().into_iter().collect(),
            group_time: s.group.time,
        }
    }

    /// Back where the checkpoint left off: the workout at the same step (in ERG if ERG held), laps, gears and segment
    /// efforts so far, and the field come up round you. Nothing rides until the next start.
    pub fn restore(&mut self, c: Checkpoint) {
        let s = &mut self.session;
        s.recorder = c.recorder;
        s.distance = c.distance;
        s.start_distance = c.start_m;
        s.climbed = c.climbed;
        if let Some(w) = c.workout {
            let workout = sim::ride::RideWorkout {
                id: w.id,
                name: w.name,
                steps: w.steps,
                ends_on_failure: w.ends_on_failure,
                planned_tss: w.planned_tss,
                session_id: w.session_id,
            };
            s.workout_part = Some(sim::ride::WorkoutPart { workout, start_sec: w.start_sec, end_sec: w.end_sec });
        }
        s.player = c.player;
        if let Some(p) = s.player.as_mut().filter(|p| p.is_paused) {
            p.toggle_pause();
        }
        s.group.rides_your_workout = !s.group.lobby && s.is_riding_workout() && s.group.pace_partner().is_none();
        s.tracker = c.tracker;
        s.lap_marks = c.lap_marks;
        s.gears = c.gears;
        s.gear_changes = c.gear_changes;
        s.feel = c.feel;
        s.segments.restore(c.efforts);
        s.event_laps_marked = c.event_laps_marked;
        s.event_finished_sec = c.event_finished_sec;
        s.event_left_sec = c.event_left_sec;
        s.group.rejoin(c.distance, c.group_time);
        for id in c.rival_ids {
            s.group.toggle_rival(id);
        }
        s.standings = s.group.standings(8);
        s.partner = s.group.partner_status();
        self.resumes = true;
    }

    /// Starts watching the rest of the race (or follows another target while watching): the recording goes back to
    /// the line and stops there, the trainer eases to a flat spin and the checkpoint is the ride to the line.
    pub fn watch_race(&mut self, target: sim::race_watch::WatchTarget) {
        if let Some(mut watch) = self.watch.take() {
            watch.follow(target, &self.session.group);
            self.watch = Some(watch);
        } else {
            if !self.can_watch() {
                return;
            }
            self.watch_seconds = self.session.recorder.seconds();
            if let Some(at) = self.at_finish.clone() {
                let s = &mut self.session;
                s.recorder = at.recorder.clone();
                s.lap_marks = at.lap_marks.clone();
                s.gear_changes = at.gear_changes.clone();
                self.events.push(super::Event::Checkpoint(Some(Box::new(at))));
            }
            self.session.handover = None;
            self.session.watching = true;
            self.watch = Some(sim::race_watch::RaceWatch::new(target, &self.session.group));
            self.session.push_trainer();
        }
        self.refresh_watch();
        self.changed();
    }

    /// Over a race's line with riders still on the road to it.
    pub fn can_watch(&self) -> bool {
        self.session.phase == sim::ride::Phase::Riding
            && self.is_race()
            && self.session.event_finished_sec.is_some()
            && self.watch.is_none()
            && !self.session.group.race_is_over()
    }

    /// The rider ahead of (or behind) the one watched, still racing.
    pub fn watch_step(&mut self, ahead: bool) {
        let Some(mut watch) = self.watch.take() else { return };
        watch.step(ahead, &self.session.group);
        self.watch = Some(watch);
        self.refresh_watch();
        self.changed();
    }

    /// The recorded distance and climbing at your line, when the ride was watched on from it.
    pub fn at_finish(&self) -> Option<&Checkpoint> {
        self.at_finish.as_ref()
    }
}
