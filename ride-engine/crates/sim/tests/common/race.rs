//! A race's field round you, ridden as ZephyrKit's `EventRaceTests.Race` rode it: one seed, one race, every time.
#![allow(dead_code)]

use sim::events::{EventKind, Finish, RideEvent};
use sim::group::GroupRide;
use sim::physics::RidePhysics;
use sim::route::Route;
use std::collections::BTreeMap;

pub fn route(id: &str) -> Route {
    world::route_library::by_id(crate::common::aeolia(), id).unwrap_or_else(|| panic!("no route {id}"))
}

pub fn event(id: &str, kind: EventKind, route_id: &str, laps: i64, field: i64, finish: Option<Finish>) -> RideEvent {
    RideEvent {
        id: id.into(),
        kind,
        name: "Test Race".into(),
        start: 0.0,
        route_id: route_id.into(),
        laps,
        band: (kind == EventKind::GroupRide).then_some((1.8, 2.3)),
        workout_id: None,
        field_size: field,
        session_id: None,
        finish,
    }
}

#[derive(Clone)]
pub struct Race {
    pub group: GroupRide,
    pub route: Route,
    pub distance: f64,
    pub speed: f64,
    pub physics: RidePhysics,
    /// Each bot's power once a second, the front rider's held W/kg, and your gap to the bunch when dropped.
    pub power: BTreeMap<i64, Vec<f64>>,
    pub pace: Vec<f64>,
    pub dropped: Vec<f64>,
}

impl Race {
    pub fn new(route_id: &str, laps: i64, field: i64, seed: u64, ftp: f64, finish: Option<Finish>) -> Self {
        let route = route(route_id);
        let ev = event("test", EventKind::Race, route_id, laps, field, finish);
        let group = GroupRide::for_event(&ev, &route, None, 72.0, ftp, 0.0, seed);
        Self {
            group,
            route,
            distance: 0.0,
            speed: 0.0,
            physics: RidePhysics::new(72.0),
            power: BTreeMap::new(),
            pace: vec![],
            dropped: vec![],
        }
    }

    /// `harbour-crit`, seed 11, FTP 230, as the Swift harness defaulted.
    pub fn crit(laps: i64, field: i64) -> Self {
        Self::new("harbour-crit", laps, field, 11, 230.0, None)
    }

    /// You ride `watts(grade)` until you're over the line and `after` seconds more, or `limit` runs out.
    pub fn ride(&mut self, limit: f64, after: f64, watts: impl Fn(f64) -> f64) {
        let dt = 0.1;
        let mut finished_at: Option<f64> = None;
        let mut ticks = 0i64;
        while (ticks as f64) * dt < limit {
            let grade = self.route.grade(self.distance);
            let power = watts(grade);
            self.group.step(&self.route, self.distance, self.speed, power, dt);
            self.speed = self.physics.advance(self.speed, power, grade, self.group.you().draft, dt);
            self.distance += self.speed * dt;
            ticks += 1;
            if ticks % 10 == 0 {
                for bot in self.group.bots() {
                    self.power.entry(bot.id).or_default().push(bot.power);
                }
                self.pace.push(self.group.pace_partner().and_then(|p| p.hold_watts_per_kg).unwrap_or(0.0));
                if let Some(gap) = self.group.race_position().and_then(|p| p.dropped_seconds) {
                    self.dropped.push(gap);
                }
            }
            if finished_at.is_none() && self.group.has_finished(0) {
                finished_at = Some(ticks as f64 * dt);
            }
            if let Some(at) = finished_at {
                if ticks as f64 * dt - at > after {
                    break;
                }
            }
        }
    }
}

/// Sitting in: about FTP on the flat, more up the climbs.
pub fn bunch_watts(grade: f64) -> f64 {
    230.0 * if grade > 0.03 { 1.2 } else { 0.97 }
}
