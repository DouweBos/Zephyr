//! The world's riders, as if Aeolia were an online lobby: six pacers on a fixed W/kg ladder with their groups and
//! 60–80 others riding the island's routes, each on their own plan. Nothing adapts to you. Riders on your road near
//! you ride in the ride's `GroupRide` at its full step (drafting, steering, formation round their leader); the rest
//! ride their own routes, at the full step near you and once a second further off. Who rides comes from the lobby
//! (`Lobby`: the backend's, or the same worked out here offline); they log on and off out of sight.

mod drawn;
mod local;
mod lobby;
mod pacers;
mod people;
mod project;
mod roster;
mod social;

use std::collections::BTreeMap;
use std::sync::Arc;

use serde::Serialize;

pub use lobby::{Lobby, LobbyRider, RIDDEN, Ridden, SLOT_S, Style, candidates, hour_at, popularity};
pub use drawn::{DRAWN, DRAWN_KEEP_M, DRAWN_M, PACER_SLOTS};
pub use pacers::{FOLLOWERS, Lap, PACER_IDS, PACERS, Pacer, PacerCard, ladder, pacer, suggested, zone, zone_for};
pub use people::{Habit, PEOPLE, PERSON_IDS, Person, people};
pub use project::{nearest, onto, parts};
pub use social::WorldEvent;

use crate::group::GroupRide;
use crate::partner::shape;
use crate::physics::RidePhysics;
use crate::rng::SeededRandom;
use crate::route::Route;

/// The routes the world's riders ride, by id: every one of Aeolia's (`RIDDEN`), its loops both ways round.
pub fn route_ids() -> Vec<String> {
    let back = RIDDEN.iter().filter(|r| r.reversible()).map(|r| format!("{}{}", r.id, world::route_library::REVERSE));
    RIDDEN.iter().map(|r| r.id.to_string()).chain(back).collect()
}
/// Works out every lap the lobby's riders are placed from on `routes` (each W/kg to the quarter, and the pacers'),
/// so a ride on the world starts without waiting for them.
pub fn warm(routes: &[Route]) {
    for route in routes {
        for quarter in 6..=18 {
            Lap::shared(route, quarter as f64 / 4.0);
        }
    }
    for p in PACERS {
        if let Some(route) = routes.iter().find(|r| r.id == p.route_id) {
            Lap::shared(route, p.watts_per_kg);
        }
    }
}

/// Riders log on and off only further than this from you, past what's drawn.
pub const HIDE_M: f64 = 800.0;
/// Within this far of you riders ride at the ride's full step; further off once a second.
pub const NEAR_M: f64 = 900.0;
pub use lobby::{OTHERS, others_at};
/// Within this many seconds of a pacer or anyone in their group, you're in it.
pub const IN_GROUP_S: f64 = 2.5;
/// A pacer on your road this close shows on the group card though you're not in their group.
pub const PACER_SHOWN_S: f64 = 30.0;
/// Offline the lobby is worked out afresh this often; a backend's lobby holds for the second.
pub const LOBBY_EVERY_S: f64 = 60.0;
pub const SERVED_FOR_S: f64 = 180.0;

/// One of the world's riders on their own route.
#[derive(Debug, Clone, PartialEq)]
pub struct WorldRider {
    pub id: i64,
    pub name: String,
    pub country: &'static str,
    pub kg: f64,
    pub watts_per_kg: f64,
    pub habit: Habit,
    /// The pacer they are, by index into `PACERS`.
    pub pacer: Option<usize>,
    pub kit: u8,
    pub build: u8,
    /// Their route, by index into the world's routes, and metres along it, laps included.
    pub route: usize,
    pub distance: f64,
    pub speed: f64,
    pub power: f64,
    pub lane: f64,
    pub lane_speed: f64,
    /// The rider they follow and their place behind them.
    pub leader: Option<i64>,
    pub rank: i64,
    /// When they drop off the group they follow, and when they log off.
    pub stays_until: f64,
    pub logs_off_at: f64,
    /// Riding in the ride's group on your road, at `local_d` on your route at the last step.
    pub local: bool,
    pub local_d: f64,
    pub near: bool,
    /// How far from you, as the crow flies, at the last second.
    pub away_m: f64,
    pub phase: f64,
    pub sprint_until: f64,
}

impl WorldRider {
    pub fn is_pacer(&self) -> bool {
        self.pacer.is_some()
    }

    pub fn ftp(&self) -> f64 {
        self.watts_per_kg * self.kg / 0.75
    }

    /// Rpm, as a group rider's: coasting under 15 W, spinning faster the harder they ride.
    pub fn cadence(&self) -> f64 {
        if self.power < 15.0 {
            return 0.0;
        }
        104f64.min(70f64.max(84.0 + 22.0 * (self.power / self.ftp() - 0.7)))
    }
}

/// The pacer's group you're in, or the nearest pacer on your road, for the group card.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PacerGroupStatus {
    pub pacer_id: i64,
    pub name: String,
    pub country: String,
    pub watts_per_kg: f64,
    /// The pacer and everyone following them.
    pub riders: usize,
    pub gap_seconds: f64,
    pub is_in: bool,
}

pub struct WorldRiders {
    pub routes: Arc<Vec<Route>>,
    pub riders: Vec<WorldRider>,
    /// Seconds since the ride began, and the unix second it began at.
    pub clock: f64,
    pub start_unix: i64,
    random: SeededRandom,
    since_coarse: f64,
    you_xy: (f64, f64),
    /// Everyone riding but you, as the lobby counts them.
    riding_count: usize,
    /// The pacer whose group the ride starts in.
    starts_with: Option<i64>,
    /// When the lobby was last worked out here, and when a backend's last came.
    lobby_at: f64,
    served_at: f64,
    /// In a workout: in no group, and nobody gives a thumbs-up.
    pub quiet: bool,
    pub group: Option<PacerGroupStatus>,
    /// Seconds ridden in each pacer's group, by pacer id.
    pub group_seconds: BTreeMap<i64, f64>,
    pub(crate) events: Vec<WorldEvent>,
    pub drawn: Vec<Option<i64>>,
    pub(crate) ridden_with: BTreeMap<i64, f64>,
    pub(crate) last_thumbs: f64,
    pub(crate) members: Vec<i64>,
    sprinted: BTreeMap<i64, f64>,
}

/// The time of day as an hour, 0 to 24.
fn hour(second: f64) -> f64 {
    second.rem_euclid(86_400.0) / 3600.0
}

impl WorldRiders {
    /// The world as it is at unix second `start_unix`, round you at `your_d` on `route`: the pacers where their day
    /// has taken them and the lobby's riders where their rides have, none beside you but the pacer's group you start
    /// in (`starts_with`).
    pub fn new(routes: Arc<Vec<Route>>, start_unix: i64, route: &Route, your_d: f64, starts_with: Option<i64>) -> Self {
        let here = route.position(your_d);
        let mut world = Self {
            routes,
            riders: vec![],
            clock: 0.0,
            start_unix,
            random: SeededRandom::new(0x7a0b_b1e5 ^ (start_unix as u64 / 60)),
            since_coarse: 0.0,
            you_xy: (here.x, here.y),
            riding_count: 0,
            starts_with,
            lobby_at: 0.0,
            served_at: f64::NEG_INFINITY,
            quiet: false,
            group: None,
            group_seconds: BTreeMap::new(),
            events: vec![],
            drawn: vec![None; DRAWN],
            ridden_with: BTreeMap::new(),
            last_thumbs: f64::NEG_INFINITY,
            members: vec![],
            sprinted: BTreeMap::new(),
        };
        let second_of_day = (start_unix as f64).rem_euclid(86_400.0);
        for k in 0..PACERS.len() {
            world.place_pacer(k, second_of_day);
        }
        world.measure();
        world.apply(&Lobby::at(start_unix), true);
        world.measure();
        world.redraw();
        world
    }

    pub fn route_index(&self, id: &str) -> Option<usize> {
        self.routes.iter().position(|r| r.id == id)
    }

    pub fn hour(&self) -> f64 {
        hour(self.now())
    }

    /// The unix second it is now in the world.
    pub fn now(&self) -> f64 {
        self.start_unix as f64 + self.clock
    }

    /// The backend's lobby: applied now, and nothing worked out here while it's fresh.
    pub fn serve(&mut self, lobby: &Lobby) {
        self.served_at = self.clock;
        self.apply(lobby, false);
    }

    pub fn find(&self, id: i64) -> Option<&WorldRider> {
        self.riders.iter().find(|r| r.id == id)
    }

    pub(crate) fn index(&self, id: i64) -> Option<usize> {
        self.riders.iter().position(|r| r.id == id)
    }

    /// Everyone riding on Aeolia, you included, as the lobby counts them.
    pub fn riding(&self) -> usize {
        self.riding_count + 1
    }

    /// The riders outside the pacers' groups.
    pub fn others(&self) -> usize {
        self.riders.iter().filter(|r| !r.is_pacer() && !self.follows_a_pacer(r)).count()
    }

    pub fn follows_a_pacer(&self, r: &WorldRider) -> bool {
        r.leader.is_some_and(|l| (PACER_IDS..PACER_IDS + PACERS.len() as i64).contains(&l))
    }

    /// The W/kg a rider out on their own wants here before the grade shapes it: their own, as their habits change it.
    pub(crate) fn wants(&self, r: &WorldRider, grade: f64) -> f64 {
        if r.is_pacer() {
            return r.watts_per_kg;
        }
        let wave = 1.0 + 0.04 * (self.clock * 0.019 + r.phase).sin();
        let habit = match r.habit {
            Habit::SitsUp if grade > 0.05 => 0.7,
            Habit::Sprinter if r.sprint_until > self.clock => 2.3,
            _ => 1.0,
        };
        r.watts_per_kg * wave * habit
    }

    /// One step of the ride's `dt`: riders on your road follow the ride's group, those near you ride their own
    /// routes at this step, the rest once a second.
    pub fn step(&mut self, dt: f64, group: &GroupRide) {
        self.clock += dt;
        self.since_coarse += dt;
        let coarse = self.since_coarse >= 1.0;
        let far_dt = self.since_coarse;
        for r in self.riders.iter_mut().filter(|r| r.local) {
            if let Some(g) = group.rider(r.id) {
                r.distance += g.distance - r.local_d;
                r.local_d = g.distance;
                r.speed = g.speed;
                r.power = g.power;
                r.lane = g.lane;
                r.lane_speed = g.lane_speed;
            }
        }
        for k in 0..self.riders.len() {
            let r = &self.riders[k];
            if r.local || r.leader.is_some() || !(r.near || coarse) {
                continue;
            }
            self.ride_own(k, if r.near { dt } else { far_dt });
        }
        for k in 0..self.riders.len() {
            let r = &self.riders[k];
            if r.local || r.leader.is_none() || !(r.near || coarse) {
                continue;
            }
            self.follow(k, if r.near { dt } else { far_dt });
        }
        if coarse {
            self.since_coarse = 0.0;
        }
    }

    fn ride_own(&mut self, k: usize, dt: f64) {
        let r = self.riders[k].clone();
        let route = &self.routes[r.route];
        let grade = route.smoothed_grade(r.distance, 30.0);
        let physics = RidePhysics::new(r.kg);
        let target = self.wants(&r, grade) * r.kg * shape(grade);
        let power = r.power + (target - r.power) * (1.0 - (-dt / 0.7).exp());
        let steps = (dt / 0.25).ceil().max(1.0);
        let mut speed = r.speed;
        for _ in 0..steps as usize {
            speed = physics.advance(speed, power, grade, 0.0, dt / steps);
        }
        let lane = Self::own_line(route, &r);
        let w = &mut self.riders[k];
        w.power = power;
        w.speed = speed;
        w.distance += speed * dt;
        glide_lane(w, lane, dt);
    }

    fn follow(&mut self, k: usize, dt: f64) {
        // Nobody follows a rider on another route: they'd be placed along the wrong road.
        let Some(lead) = self.riders[k].leader.and_then(|id| self.index(id)).filter(|&l| self.riders[l].route == self.riders[k].route) else {
            self.riders[k].leader = None;
            return;
        };
        let (lead_d, speed) = (self.riders[lead].distance, self.riders[lead].speed);
        let (place, lane) = self.place_of(&self.riders[k], lead_d, speed);
        let route = &self.routes[self.riders[k].route];
        let grade = route.smoothed_grade(lead_d, 30.0);
        let r = &mut self.riders[k];
        let error = place - r.distance;
        // Into their place gently, never more than 0.8 m/s faster or slower than the group; far out, at once. One
        // dropped far behind in sight (left behind on your road) rides on alone rather than jump.
        if error.abs() > 30.0 && r.away_m <= HIDE_M {
            r.leader = None;
            r.stays_until = f64::INFINITY;
        } else if error.abs() > 30.0 {
            r.distance = place;
        } else {
            r.distance += speed * dt + (error * 0.5).clamp(-0.8, 0.8) * dt;
        }
        r.speed = speed;
        r.power = RidePhysics::new(r.kg).steady_power(speed, grade, 0.35);
        glide_lane(r, lane, dt);
    }

    /// Where everyone is from you, and who's near.
    fn measure(&mut self) {
        let (x, y) = self.you_xy;
        for r in &mut self.riders {
            let p = self.routes[r.route].position(r.distance);
            r.away_m = (p.x - x).hypot(p.y - y);
            r.near = r.away_m < NEAR_M;
        }
    }

    /// Once a second: comings and goings out of sight, who rides on your road, the group you're in, and who's drawn.
    pub fn second(&mut self, group: &mut GroupRide, route: &Route, your_d: f64, your_speed: f64) {
        let here = route.position(your_d);
        self.you_xy = (here.x, here.y);
        self.measure();
        self.sprints();
        self.come_and_go(group);
        // Offline, or between a backend's lobbies, the same lobby worked out here.
        if self.clock - self.lobby_at >= LOBBY_EVERY_S && self.clock - self.served_at >= SERVED_FOR_S {
            self.lobby_at = self.clock;
            let lobby = Lobby::at(self.now().floor() as i64);
            self.apply(&lobby, false);
        }
        self.log_off();
        self.local(group, route, your_d);
        self.hold(group);
        self.watch_your_group(group, your_speed);
        self.thumbs_up(group, your_speed);
        self.redraw();
    }

    pub fn take_events(&mut self) -> Vec<WorldEvent> {
        std::mem::take(&mut self.events)
    }

    /// The pacer's group a ride starts in: you at the back of it, at its speed, where it is on your route.
    pub fn start_with(&self, pacer_id: i64, route: &Route) -> Option<(f64, f64)> {
        let p = self.find(pacer_id)?;
        let own = &self.routes[p.route];
        let d = if own.id == route.id {
            onto(own, p.distance, route, route.wrap(p.distance), 400.0).unwrap_or(route.wrap(p.distance))
        } else {
            let pos = own.position(p.distance);
            let (d, off) = nearest(route, pos.x, pos.y, route.length_m() / 2.0, route.length_m());
            if off > 20.0 {
                return None;
            }
            d
        };
        let tail = self.riders.iter().filter(|r| r.leader == Some(pacer_id)).map(|r| r.distance - p.distance).fold(0.0, f64::min);
        let d = d + tail - 3.0;
        Some((if route.is_loop { d.rem_euclid(route.length_m()) } else { d.max(0.0) }, p.speed))
    }
}

/// Across the road towards `goal` at no more than 0.8 m/s, as group riders steer.
fn glide_lane(r: &mut WorldRider, goal: f64, dt: f64) {
    let wanted = ((goal - r.lane) * 1.0).clamp(-0.8, 0.8);
    r.lane_speed += (wanted - r.lane_speed).clamp(-dt, dt);
    r.lane += r.lane_speed * dt;
}
