//! You riding `watts(grade)` through your own physics beside a pacer's group, as ZephyrKit's group tests rode a group.
#![allow(dead_code)]

use sim::group::{GroupRide, GroupRider, Role, band, place};
use sim::physics::RidePhysics;
use sim::rng::SeededRandom;
use sim::route::Route;

/// A library route by id, built by the world crate from the repository's Aeolia.
pub fn route(id: &str) -> Route {
    world::route_library::by_id(crate::common::aeolia(), id).unwrap_or_else(|| panic!("no route {id}"))
}

pub const PACER: i64 = 900;

/// You at `at` on the back of a pacer's group at a share of your FTP, with `followers` in formation behind them, seeded.
pub fn led(route: &Route, at: f64, seed: u64, kg: f64, ftp: f64, followers: usize) -> GroupRide {
    let mut group = GroupRide::alone(seed, kg, ftp, at, route.is_loop);
    group.lobby = true;
    let mut random = SeededRandom::new(seed);
    let wkg = (ftp / kg * 0.72 * 10.0).round() / 10.0;
    // You ride the place behind the last follower, so nobody stands on you.
    let b = band(route, at, 10.0);
    let (behind, your_lane) = place(-(followers as i64 + 1), b, 0.0, 1.0);
    let lead_d = at - behind;
    group.riders[0].lane = your_lane;
    // The pacer rides the group's right-hand line, as in the world, so the place beside them is free.
    group.admit(GroupRider::new(PACER, "Ansel Hart", 72.0, (wkg * 72.0 / 0.72).round(), lead_d, b.right, Role::PacePartner, 0.72, 0, 0.8, 1.3, Some(wkg)));
    for k in 0..followers {
        let rider_kg = random.double_closed(56.0, 88.0);
        let rank = -(k as i64 + 1);
        let (d, lane) = place(rank, b, lead_d, 1.0);
        let reaction = random.double_closed(0.4, 1.2);
        let phase = random.double_closed(0.0, 2.0 * std::f64::consts::PI);
        let mut f = GroupRider::new(1000 + k as i64, &format!("Rider {k}"), rider_kg, (rider_kg * wkg / 0.62).round(), d, lane, Role::Group, 0.65, rank, reaction, phase, None);
        f.leader = Some(PACER);
        // Nobody rides before the start of a route that isn't a loop.
        f.is_on_road = route.is_loop || d >= 0.0;
        group.admit(f);
    }
    group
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
        Self::with(route, at, seed, 72.0, 260.0, 9)
    }

    pub fn with(route: &Route, at: f64, seed: u64, kg: f64, ftp: f64, followers: usize) -> Self {
        Self { group: led(route, at, seed, kg, ftp, followers), route: route.clone(), distance: at, speed: 0.0, physics: RidePhysics::new(kg) }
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

    /// Gaps to the pacer's followers.
    pub fn gaps(&self) -> Vec<f64> {
        self.group.bots().iter().filter(|b| b.role == Role::Group && b.is_on_road).map(|b| b.distance - self.distance).collect()
    }
}
