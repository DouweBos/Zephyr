//! The end of a ride (`ZephyrRideSession.finish`): the trainer released, and a ride of a minute or more saved as an
//! activity with its laps, gears, distance and climbing, the workout part's load and compliance, and the event result.

use super::{Phase, RideSession};
use crate::events::EventResult;
use crate::segments::SegmentEffort;
use crate::trainer::RoadFeel;
use crate::workout::{Control, RideActivity, TrainerCommand, WorkoutCompliance};
use std::collections::BTreeMap;

/// Coggan's zone floors as fractions of FTP, zones 1 to 7 (`PowerZones.all`).
const ZONE_FLOORS: [f64; 7] = [0.0, 0.56, 0.76, 0.91, 1.06, 1.21, 1.50];

#[derive(Debug, Clone, PartialEq)]
pub struct RideSummary {
    pub activity: RideActivity,
    /// The plan's load for the session when it was only part of the ride: the workout, or an event left at the fence.
    pub session_tss: Option<f64>,
    pub session_id: Option<String>,
    pub workout_id: Option<String>,
    pub compliance: Option<WorkoutCompliance>,
    pub segment_efforts: Vec<SegmentEffort>,
    pub event_result: Option<EventResult>,
}

/// Seconds in each power zone, counting only pedalled seconds (`TrainingSummary.timeInZones(power:ftp:)`).
pub fn time_in_zones(power: &[f64], ftp: f64) -> BTreeMap<i64, i64> {
    let mut zones = BTreeMap::new();
    if ftp <= 0.0 {
        return zones;
    }
    for &watts in power.iter().filter(|&&w| w > 0.0) {
        let zone = ZONE_FLOORS.iter().rposition(|&floor| watts / ftp >= floor).unwrap_or(0) as i64 + 1;
        *zones.entry(zone).or_insert(0) += 1;
    }
    zones
}

impl RideSession {
    /// Ends the ride and releases the trainer (its commands wait in `take_commands`); None under a minute.
    pub fn finish(&mut self) -> Option<RideSummary> {
        if self.phase != Phase::Riding {
            return None;
        }
        self.release();
        self.phase = Phase::Finished;
        if self.recorder.seconds() < 60 {
            return None;
        }
        let seconds = self.recorder.seconds();
        let name = self
            .event
            .as_ref()
            .map(|e| e.name.clone())
            .or_else(|| self.workout_part.as_ref().map(|p| p.workout.name.clone()))
            .unwrap_or_else(|| self.route.name.clone());
        let mut activity = self.recorder.activity(&name, self.ftp, self.threshold_hr);
        if !self.indoor {
            activity.distance_m = Some(self.ridden());
            activity.elevation_m = Some(self.climbed);
        }
        activity.laps = if self.lap_marks.is_empty() { vec![] } else { self.recorder.laps(&self.lap_marks) };
        if !self.gear_changes.is_empty() {
            activity.gear_changes = Some(self.gear_changes.clone());
        }
        let mut session_tss = None;
        // A stand-in left at the fence is judged on the event part; the free ride after it counts toward fitness.
        if let (Some(left), Some(_), None) = (self.event_left_sec, &self.event_session_id, &self.workout_part) {
            session_tss = self.recorder.load(0, left, self.ftp, self.threshold_hr);
        }
        let mut compliance = None;
        if let Some(part) = &self.workout_part {
            let (from, to) = (part.start_sec, part.end_sec.unwrap_or(seconds));
            // Free riding round the workout counts toward fitness; the plan judges the session on the workout alone.
            if (from, to) != (0, seconds) {
                session_tss = self.recorder.load(from, to, self.ftp, self.threshold_hr);
            }
            let n = self.recorder.power.len() as i64;
            let (a, b) = (from.clamp(0, n) as usize, to.clamp(0, n) as usize);
            let power = &self.recorder.power[a..b.max(a)];
            compliance = Some(self.tracker.compliance(
                session_tss.or(activity.tss),
                part.workout.planned_tss,
                time_in_zones(power, self.ftp),
            ));
        }
        let event_result =
            self.event.as_ref().and_then(|e| self.group.event_result(&e.id, Some(self.group.riders.len() as i64), 10));
        Some(RideSummary {
            activity,
            session_tss,
            session_id: self
                .workout_part
                .as_ref()
                .and_then(|p| p.workout.session_id.clone())
                .or(self.event_session_id.clone()),
            workout_id: self.workout_part.as_ref().map(|p| p.workout.id.clone()),
            compliance,
            segment_efforts: self.segments.efforts.clone(),
            event_result,
        })
    }

    /// Ends the ride without saving it.
    pub fn discard(&mut self) {
        self.release();
        self.phase = Phase::Finished;
    }

    fn release(&mut self) {
        let commands: Vec<TrainerCommand> = self.director_commands(Control::Released, RoadFeel::OFF);
        self.queue(commands);
    }
}
