//! You riding `watts(grade)` through your own physics beside a group ride, as ZephyrKit's group tests rode it.
#![allow(dead_code)]

use sim::group::GroupRide;
use sim::partner::{Pace, PacePartner};
use sim::physics::RidePhysics;
use sim::route::Route;

/// A library route by id, built by the world crate from the repository's Aeolia.
pub fn route(id: &str) -> Route {
    world::route_library::by_id(crate::common::aeolia(), id).unwrap_or_else(|| panic!("no route {id}"))
}

pub fn ansel(watts_per_kg: f64) -> PacePartner {
    PacePartner { name: "Ansel Hart".into(), watts_per_kg, pace: Pace::Endurance, is_workout_target: false }
}

pub struct Rig {
    pub group: GroupRide,
    pub route: Route,
    pub distance: f64,
    pub speed: f64,
    pub physics: RidePhysics,
}

impl Rig {
    pub fn new(route: &Route, at: f64, seed: u64) -> Self {
        Self::with(route, at, seed, 72.0, 260.0, None)
    }

    pub fn with(route: &Route, at: f64, seed: u64, kg: f64, ftp: f64, partner: Option<&PacePartner>) -> Self {
        Self {
            group: GroupRide::new(seed, kg, ftp, at, route.is_loop, partner),
            route: route.clone(),
            distance: at,
            speed: 0.0,
            physics: RidePhysics::new(kg),
        }
    }

    pub fn ride(&mut self, seconds: f64, dt: f64, mut each: impl FnMut(&GroupRide), watts: impl Fn(f64) -> f64) {
        for _ in 0..(seconds / dt) as usize {
            let grade = self.route.grade(self.distance);
            let power = watts(grade);
            self.group.step(&self.route, self.distance, self.speed, power, dt);
            self.speed = self.physics.advance(self.speed, power, grade, self.group.you().draft, dt);
            self.distance += self.speed * dt;
            each(&self.group);
        }
    }

    pub fn go(&mut self, seconds: f64, watts: impl Fn(f64) -> f64) {
        self.ride(seconds, 0.05, |_| {}, watts);
    }

    /// Gaps to the group's riders on the road (not the solo riders on their own ride).
    pub fn gaps(&self) -> Vec<f64> {
        use sim::group::Role;
        self.group.bots().iter().filter(|b| b.role == Role::Group && b.is_on_road).map(|b| b.distance - self.distance).collect()
    }
}
