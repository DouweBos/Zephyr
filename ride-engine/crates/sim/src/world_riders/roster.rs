//! Who rides: the pacers placed where their day has taken them with their groups, people logging on (most near
//! you, some on your road, the rest anywhere on their route, never in sight) and off, and sprinters' lines.

use super::people::{self, Habit, Person, people};
use super::{FOLLOWERS, HIDE_M, Lap, NEAR_SHARE, NEAR_SPAWN_M, ON_YOUR_ROAD_SHARE, PACERS, ROAD_CELL_M, WorldRider, WorldRiders, YOUR_ROAD_M, others_at};
use crate::group::{band, lanes, place};
use crate::partner::{KG, shape};
use crate::physics::RidePhysics;
use crate::route::Route;
use crate::surface::SegmentKind;

impl WorldRiders {
    pub(super) fn place_pacer(&mut self, k: usize, second_of_day: f64) {
        let p = PACERS[k];
        let Some(r) = self.route_index(p.route_id) else { return };
        let route = &self.routes[r];
        let lap = Lap::ride(route, p.watts_per_kg);
        let distance = lap.distance(second_of_day);
        let speed = (lap.distance(second_of_day + 1.0) - distance).rem_euclid(route.length_m()).min(20.0);
        let lane = band(route, distance, 10.0).right;
        self.riders.push(WorldRider {
            id: p.id,
            name: p.name.into(),
            country: p.country,
            kg: KG,
            watts_per_kg: p.watts_per_kg,
            habit: Habit::Steady,
            pacer: Some(k),
            kit: p.look,
            build: (k % 4) as u8,
            route: r,
            distance,
            speed,
            power: p.watts_per_kg * KG,
            lane,
            lane_speed: 0.0,
            leader: None,
            rank: 0,
            stays_until: f64::INFINITY,
            logs_off_at: f64::INFINITY,
            local: false,
            local_d: 0.0,
            near: false,
            away_m: f64::INFINITY,
            phase: 1.3 + k as f64,
            sprint_until: 0.0,
        });
        let count = self.random.int_closed(FOLLOWERS.0 as i64, FOLLOWERS.1 as i64) as usize;
        for _ in 0..count {
            let Some(person) = self.pick_person(Some(p.watts_per_kg)) else { break };
            let rank = self.free_rank(p.id);
            let mut f = self.rider_for(&person, r, distance, 0.0);
            f.leader = Some(p.id);
            f.rank = rank;
            f.speed = speed;
            f.stays_until = self.random.double_closed(600.0, 7200.0);
            f.logs_off_at = f.stays_until + self.random.double_closed(300.0, 1800.0);
            f.distance = self.place_of(&f, distance, speed).0;
            f.lane = self.place_of(&f, distance, speed).1;
            self.riders.push(f);
        }
    }

    /// Someone not riding yet, likely to ride at this hour, near `around` W/kg when given.
    pub(super) fn pick_person(&mut self, around: Option<f64>) -> Option<Person> {
        self.pick_person_where(around, false)
    }

    /// As `pick_person`, of those whose route rides your road when `on_your_road`.
    pub(super) fn pick_person_where(&mut self, around: Option<f64>, on_your_road: bool) -> Option<Person> {
        let now = self.hour();
        let weights: Vec<f64> = people()
            .iter()
            .map(|p| {
                if self.riders.iter().any(|r| r.id == p.id) || (on_your_road && !self.road_routes.iter().any(|r| r == p.route)) {
                    return 0.0;
                }
                let level = match around {
                    // A group's riders hold its pace easily: a little under it up to well over.
                    Some(w) if p.watts_per_kg < w * 0.9 || p.watts_per_kg > w * 1.6 || p.habit == Habit::Hammer => 0.0,
                    _ => 1.0,
                };
                people::likes(p, now) * level
            })
            .collect();
        let total: f64 = weights.iter().sum();
        if total <= 0.0 {
            return None;
        }
        let mut pick = self.random.double_half_open(0.0, total);
        for (k, w) in weights.iter().enumerate() {
            if pick < *w {
                return Some(people()[k].clone());
            }
            pick -= w;
        }
        None
    }

    pub(super) fn rider_for(&mut self, p: &Person, route: usize, distance: f64, speed: f64) -> WorldRider {
        let minutes = p.minutes * self.random.double_closed(0.7, 1.2);
        WorldRider {
            id: p.id,
            name: p.name.clone(),
            country: p.country,
            kg: p.kg,
            watts_per_kg: p.watts_per_kg,
            habit: p.habit,
            pacer: None,
            kit: p.kit,
            build: p.build,
            route,
            distance,
            speed,
            power: p.watts_per_kg * p.kg,
            lane: 3.0,
            lane_speed: 0.0,
            leader: None,
            rank: 0,
            stays_until: f64::INFINITY,
            logs_off_at: self.clock + minutes * 60.0,
            local: false,
            local_d: 0.0,
            near: false,
            away_m: f64::INFINITY,
            phase: self.random.double_closed(0.0, 2.0 * std::f64::consts::PI),
            sprint_until: 0.0,
        }
    }

    /// The next place behind `leader` nobody holds: beside them first, then the rows behind.
    pub(crate) fn free_rank(&self, leader: i64) -> i64 {
        let held: Vec<i64> = self.riders.iter().filter(|r| r.leader == Some(leader)).map(|r| r.rank).collect();
        (1..).map(|k: i64| -k).find(|r| !held.contains(r)).unwrap()
    }

    pub fn group_size(&self, leader: i64) -> usize {
        self.riders.iter().filter(|r| r.leader == Some(leader)).count()
    }

    /// A follower's place behind their leader at `lead_d` riding `speed`, and its lane.
    pub(super) fn place_of(&self, r: &WorldRider, lead_d: f64, speed: f64) -> (f64, f64) {
        let route = &self.routes[r.route];
        let steep = (route.smoothed_grade(lead_d, 30.0) / 0.08).clamp(0.0, 1.0);
        let band = band(route, lead_d, 10f64.max(speed * 2.5));
        let (d, lane) = place(r.rank, band, lead_d, 1.0 + 1.5 * steep);
        (d + 0.4 * (self.clock * 0.03 + r.phase).sin(), lane)
    }

    /// The line a rider out on their own rides: a pacer the group's right-hand line, others a metre outside it.
    pub(super) fn own_line(route: &Route, r: &WorldRider) -> f64 {
        let b = band(route, r.distance, 10f64.max(r.speed * 2.5));
        if r.is_pacer() {
            return b.right;
        }
        let open = lanes(route, r.distance);
        (open.0 + 0.1).max(b.left - 1.0)
    }

    /// Someone (and maybe a friend or two) logs on: somewhere on their route at least `clear` metres from you, most
    /// within a few kilometres of you, as a lobby's riders are spread over the roads its riders are on.
    pub(super) fn log_on(&mut self, clear: f64, under_way: bool) -> bool {
        let roll = self.random.double_closed(0.0, 1.0);
        let (on_road, near) = (roll < ON_YOUR_ROAD_SHARE, roll < NEAR_SHARE);
        let mut chosen = None;
        for attempt in 0..if near { 8 } else { 1 } {
            let Some(person) = self.pick_person_where(None, on_road).or_else(|| self.pick_person(None)) else { return false };
            let route = self.route_index(person.route).or_else(|| (!self.routes.is_empty()).then(|| self.random.int_half_open(0, self.routes.len() as i64) as usize));
            let Some(r) = route else { return false };
            let spot = if on_road { self.spot_on_your_road(r, clear) } else if near { self.spot_near(r, clear) } else { None };
            // Nobody whose route comes near: the last one asked logs on anywhere on theirs.
            let spot = spot.or_else(|| (!near || attempt == 7).then(|| self.spot_anywhere(r, clear)).flatten());
            if let Some(d) = spot {
                chosen = Some((person, r, d));
                break;
            }
        }
        let Some((person, r, d)) = chosen else { return false };
        let grade = self.routes[r].smoothed_grade(d, 30.0);
        let speed = RidePhysics::new(person.kg).steady_speed(person.watts_per_kg * person.kg * shape(grade), grade, 0.0);
        let mut lead = self.rider_for(&person, r, d, speed);
        // Out already, they've ridden some of their ride.
        if under_way {
            lead.logs_off_at = self.clock + (lead.logs_off_at - self.clock) * self.random.double_closed(0.2, 1.0);
        }
        lead.lane = Self::own_line(&self.routes[r], &lead);
        let friends = match self.random.int_half_open(0, 20) {
            0..=16 => 0,
            17 | 18 => 1,
            _ => 2,
        };
        let id = lead.id;
        let logs_off = lead.logs_off_at;
        self.riders.push(lead);
        for _ in 0..friends {
            let Some(friend) = self.pick_person(Some(person.watts_per_kg * 0.95)) else { break };
            let mut f = self.rider_for(&friend, r, d, speed);
            f.leader = Some(id);
            f.rank = self.free_rank(id);
            f.logs_off_at = logs_off;
            let (fd, lane) = self.place_of(&f, d, speed);
            f.distance = fd;
            f.lane = lane;
            self.riders.push(f);
        }
        true
    }

    /// Anywhere on route `r` at least `clear` metres from you.
    pub(super) fn spot_anywhere(&mut self, r: usize, clear: f64) -> Option<f64> {
        let length = self.routes[r].length_m();
        for _ in 0..24 {
            let d = self.random.double_half_open(0.0, length);
            let p = self.routes[r].position(d);
            if (p.x - self.you_xy.0).hypot(p.y - self.you_xy.1) > clear {
                return Some(d);
            }
        }
        None
    }

    pub(super) fn map_your_road(&mut self, route: &Route, your_d: f64) {
        self.road_at = your_d;
        self.your_road.clear();
        let (lo, hi) = (your_d - YOUR_ROAD_M.0, your_d + YOUR_ROAD_M.1);
        let mut d = if route.is_loop { lo } else { lo.max(0.0) };
        let end = if route.is_loop { hi } else { hi.min(route.length_m()) };
        while d <= end {
            let p = route.position(d);
            self.your_road.insert(((p.x / ROAD_CELL_M).floor() as i64, (p.y / ROAD_CELL_M).floor() as i64));
            d += 20.0;
        }
        let rides = |w: &Self, r: &Route| (0..(r.length_m() / 40.0) as usize).any(|k| w.on_your_road(r.position(k as f64 * 40.0)));
        self.road_routes = self.routes.iter().filter(|r| rides(self, r)).map(|r| r.id.clone()).collect();
    }

    pub(super) fn on_your_road(&self, p: crate::route::RoutePosition) -> bool {
        self.your_road.contains(&((p.x / ROAD_CELL_M).floor() as i64, (p.y / ROAD_CELL_M).floor() as i64))
    }

    /// Somewhere route `r` rides your road (either way) a few kilometres off, at least `clear` metres from you.
    pub(super) fn spot_on_your_road(&mut self, r: usize, clear: f64) -> Option<f64> {
        let route = &self.routes[r];
        let steps = (route.length_m() / 40.0).ceil() as usize;
        let spots: Vec<f64> = (0..steps)
            .map(|k| k as f64 * 40.0)
            .filter(|&d| {
                let p = route.position(d);
                self.on_your_road(p)
                    && (p.x - self.you_xy.0).hypot(p.y - self.you_xy.1) > clear
            })
            .collect();
        if spots.is_empty() {
            return None;
        }
        let k = self.random.int_half_open(0, spots.len() as i64) as usize;
        Some(spots[k])
    }

    /// Somewhere on route `r` between `clear` and `NEAR_SPAWN_M` from you, if it comes that close.
    pub(super) fn spot_near(&mut self, r: usize, clear: f64) -> Option<f64> {
        let route = &self.routes[r];
        let away = |d: f64| {
            let p = route.position(d);
            (p.x - self.you_xy.0).hypot(p.y - self.you_xy.1)
        };
        let steps = (route.length_m() / 100.0).ceil() as usize;
        let spots: Vec<f64> = (0..steps).map(|k| k as f64 * 100.0).filter(|&d| (clear..NEAR_SPAWN_M).contains(&away(d))).collect();
        if spots.is_empty() {
            return None;
        }
        let k = self.random.int_half_open(0, spots.len() as i64) as usize;
        Some(spots[k])
    }

    /// Sprinters go for a sprint segment's line once a lap when it's 250 m off.
    pub(super) fn sprints(&mut self) {
        for k in 0..self.riders.len() {
            let r = &self.riders[k];
            if r.habit != Habit::Sprinter || r.sprint_until > self.clock {
                continue;
            }
            let route = &self.routes[r.route];
            let into = route.wrap(r.distance);
            let line = route.segments.iter().filter(|s| s.segment.kind == SegmentKind::Sprint).map(|s| s.end_m - into).find(|g| (0.0..250.0).contains(g));
            if let Some(gap) = line {
                let lap = (r.distance / route.length_m().max(1.0)).floor();
                if self.sprinted.get(&r.id) != Some(&lap) {
                    self.sprinted.insert(r.id, lap);
                    self.riders[k].sprint_until = self.clock + (gap / r.speed.max(5.0)).min(14.0);
                }
            }
        }
    }

    pub(super) fn log_off_and_on(&mut self) {
        let clock = self.clock;
        let gone: Vec<i64> =
            self.riders.iter().filter(|r| r.logs_off_at <= clock && !r.local && r.away_m > HIDE_M && !r.is_pacer()).map(|r| r.id).collect();
        for id in gone {
            // Their friends ride on alone, as they'd ride on after a goodbye.
            if self.riders.iter().any(|r| r.leader == Some(id) && (r.local || r.away_m <= HIDE_M)) {
                continue;
            }
            self.riders.retain(|r| r.id != id && r.leader != Some(id));
        }
        let target = others_at(self.hour());
        let others = self.others();
        if others < target {
            self.log_on(HIDE_M, false);
        } else if others > target + 3 {
            let k = self.random.int_half_open(0, self.riders.len().max(1) as i64) as usize;
            if let Some(r) = self.riders.get_mut(k).filter(|r| !r.is_pacer() && r.leader.is_none()) {
                r.logs_off_at = r.logs_off_at.min(clock);
            }
        }
    }

}
