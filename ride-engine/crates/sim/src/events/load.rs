//! What an event is expected to cost a rider (ZephyrKit `Events/EventLoad.swift`).

use super::{EventKind, RideEvent};
use crate::partner::PacePartner;
use crate::physics::RidePhysics;
use crate::route::Route;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct EventLoad {
    pub minutes: i64,
    pub intensity_factor: f64,
}

impl EventLoad {
    pub fn tss(&self) -> f64 {
        self.minutes as f64 / 60.0 * self.intensity_factor * self.intensity_factor * 100.0
    }

    pub fn needs_recovery(&self) -> bool {
        self.tss() >= 100.0 || (self.intensity_factor >= 0.85 && self.tss() >= 30.0)
    }

    pub fn is_high_intensity(&self) -> bool {
        self.intensity_factor >= 0.9
    }
}

/// Race intensity factor by duration in minutes; linear between the points, flat beyond them.
pub const RACE_CURVE: [(f64, f64); 5] = [(20.0, 1.08), (30.0, 1.05), (60.0, 1.0), (150.0, 0.92), (240.0, 0.88)];

pub fn race_intensity(minutes: f64) -> f64 {
    let (first, last) = (RACE_CURVE[0], RACE_CURVE[RACE_CURVE.len() - 1]);
    if minutes <= first.0 {
        return first.1;
    }
    if minutes >= last.0 {
        return last.1;
    }
    for w in RACE_CURVE.windows(2) {
        let (a, b) = (w[0], w[1]);
        if minutes <= b.0 {
            return a.1 + (b.1 - a.1) * (minutes - a.0) / (b.0 - a.0);
        }
    }
    last.1
}

/// A race ridden solo at a steady `power`: its laps, or to a summit finish the laps before and the last to the top.
pub fn race_seconds(event: &RideEvent, route: &Route, physics: &RidePhysics, power: f64) -> f64 {
    let lap = physics.estimated_seconds(route, power);
    match (event.is_summit_finish(), route.summit_m()) {
        (true, Some(summit)) => lap * (event.laps - 1) as f64 + physics.estimated_seconds_to(route, power, summit, true),
        _ => lap * event.laps as f64,
    }
}

/// The load an event puts on a rider; a group workout's comes from its template, `(indoor minutes, intensity factor)`.
pub fn estimate(event: &RideEvent, route: &Route, workout: Option<(i64, f64)>, ftp: f64, kg: f64) -> Option<EventLoad> {
    if ftp <= 0.0 {
        return None;
    }
    match event.kind {
        EventKind::GroupWorkout => workout.map(|(minutes, intensity_factor)| EventLoad { minutes, intensity_factor }),
        EventKind::GroupRide => {
            let leader = event.leader_watts_per_kg().unwrap_or(2.0);
            let seconds = RidePhysics::new(PacePartner::KG).estimated_seconds(route, leader * PacePartner::KG) * event.laps as f64;
            Some(EventLoad { minutes: (seconds / 60.0).round() as i64, intensity_factor: 1.2f64.min(leader * kg / ftp) })
        }
        EventKind::Race => {
            let physics = RidePhysics::new(kg);
            let (mut intensity, mut seconds) = (1.0, 0.0);
            for _ in 0..3 {
                seconds = race_seconds(event, route, &physics, intensity * ftp);
                intensity = race_intensity(seconds / 60.0);
            }
            Some(EventLoad { minutes: (seconds / 60.0).round() as i64, intensity_factor: intensity })
        }
    }
}
