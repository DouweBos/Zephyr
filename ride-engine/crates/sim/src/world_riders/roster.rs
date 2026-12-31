//! Who rides: the pacers placed where their day has taken them, and the lobby's riders (`Lobby`) where their rides
//! have taken them since they logged on; never anyone new in sight, nobody gone while in sight, and the far ones
//! put back where the lobby has them as each fresh one arrives. Sprinters' lines too.

use super::people::Habit;
use super::{HIDE_M, Lap, Lobby, LobbyRider, PACERS, WorldRider, WorldRiders};
use crate::group::{band, lanes, place};
use crate::partner::KG;
use crate::route::Route;
use crate::surface::SegmentKind;

/// The W/kg a lobby rider is placed at, to the quarter: their own to within a few percent, and few laps to work out.
pub fn placing_wkg(watts_per_kg: f64) -> f64 {
    (watts_per_kg * 4.0).round() / 4.0
}

/// At the start nobody rides closer than this to you but the pacer's group you start in.
const START_CLEAR_M: f64 = 150.0;

impl WorldRiders {
    pub(super) fn place_pacer(&mut self, k: usize, second_of_day: f64) {
        let p = PACERS[k];
        let Some(r) = self.route_index(p.route_id) else { return };
        let route = &self.routes[r];
        let lap = Lap::shared(route, p.watts_per_kg);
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

    /// Where lobby rider `l` is now on route `r`, riding their own pace since logging on: the same for every client.
    fn lobby_place(&mut self, l: &LobbyRider, r: usize) -> (f64, f64) {
        let now = self.now();
        let route = &self.routes[r];
        let lap = Lap::shared(route, placing_wkg(l.watts_per_kg));
        let t0 = lap.second_at(l.start_fraction * lap.length_m);
        let t = t0 + (now - l.on_at as f64);
        let d = lap.distance(t);
        let speed = (lap.distance(t + 1.0) - d).rem_euclid(lap.length_m.max(1.0)).min(20.0);
        (d, speed)
    }

    fn rider_for(&mut self, l: &LobbyRider, route: usize, distance: f64, speed: f64) -> WorldRider {
        WorldRider {
            id: l.id,
            name: l.name.clone(),
            country: crate::world_riders::people::country(&l.country),
            kg: l.kg,
            watts_per_kg: l.watts_per_kg,
            habit: l.habit,
            pacer: None,
            kit: l.kit,
            build: l.build,
            route,
            distance,
            speed,
            power: l.watts_per_kg * l.kg,
            lane: 3.0,
            lane_speed: 0.0,
            leader: None,
            rank: 0,
            stays_until: f64::INFINITY,
            logs_off_at: (l.off_at as f64 - self.start_unix as f64).max(self.clock),
            local: false,
            local_d: 0.0,
            near: false,
            away_m: f64::INFINITY,
            phase: (l.id as f64 * 2.399_963).rem_euclid(2.0 * std::f64::consts::PI),
            sprint_until: 0.0,
        }
    }

    /// A fresh lobby: the riders it has that aren't here come in where they are, if that's out of sight (at the start,
    /// anywhere but beside you); those it no longer has log off once out of sight; pacers' groups take on and lose
    /// riders as it says; and riders far off go back to where it has them, as the client of a real lobby catches up.
    pub fn apply(&mut self, lobby: &Lobby, start: bool) {
        self.riding_count = lobby.riding;
        let clock = self.clock;
        let ids: std::collections::HashMap<i64, Option<i64>> = lobby.riders.iter().map(|l| (l.id, l.leader)).collect();
        for r in self.riders.iter_mut().filter(|r| !r.is_pacer()) {
            match ids.get(&r.id) {
                None => {
                    r.logs_off_at = r.logs_off_at.min(clock);
                    if r.leader.is_some_and(|l| (super::PACER_IDS..super::PACER_IDS + 6).contains(&l)) {
                        r.stays_until = r.stays_until.min(clock);
                    }
                }
                Some(leader) => {
                    let in_a_pacers_group = r.leader.is_some_and(|l| (super::PACER_IDS..super::PACER_IDS + 6).contains(&l));
                    if in_a_pacers_group && *leader != r.leader {
                        r.stays_until = r.stays_until.min(clock);
                    }
                }
            }
        }
        for l in &lobby.riders {
            let Some(route) = self.route_index(&l.route_key()) else { continue };
            if let Some(k) = self.index(l.id) {
                self.riders[k].logs_off_at = (l.off_at as f64 - self.start_unix as f64).max(clock);
                let far = !self.riders[k].local && self.riders[k].away_m > HIDE_M;
                let led = self.riders.iter().any(|o| o.leader == Some(l.id));
                // Out on another ride since: on its route from out of sight, as if they'd logged off and on again.
                if far && self.riders[k].route != route && l.leader.is_none() && self.riders[k].leader.is_none() && !led {
                    let (d, speed) = self.lobby_place(l, route);
                    let p = self.routes[route].position(d);
                    if (p.x - self.you_xy.0).hypot(p.y - self.you_xy.1) > HIDE_M {
                        let lane = Self::own_line(&self.routes[route], &self.riders[k]);
                        let w = &mut self.riders[k];
                        (w.route, w.distance, w.speed, w.lane, w.lane_speed) = (route, d, speed, lane, 0.0);
                    }
                    continue;
                }
                let own = self.riders[k].route;
                // Only out of view at both ends: nobody jumps into sight to match the server.
                if far && own == route {
                    match l.leader {
                        Some(lead)
                            if self.riders[k].leader.is_none() && self.find(lead).is_some_and(|h| !h.local && h.away_m > HIDE_M && h.route == own) =>
                        {
                            let rank = self.free_rank(lead);
                            let w = &mut self.riders[k];
                            w.leader = Some(lead);
                            w.rank = rank;
                            w.stays_until = f64::INFINITY;
                        }
                        None if self.riders[k].leader.is_none() => {
                            let (d, speed) = self.lobby_place(l, route);
                            let p = self.routes[route].position(d);
                            if (p.x - self.you_xy.0).hypot(p.y - self.you_xy.1) <= HIDE_M {
                                continue;
                            }
                            let w = &mut self.riders[k];
                            w.distance = d;
                            w.speed = speed;
                        }
                        _ => {}
                    }
                }
                continue;
            }
            let mut r = match l.leader {
                Some(lead) => {
                    let Some(h) = self.find(lead).cloned() else { continue };
                    if h.route != route {
                        continue;
                    }
                    let mut f = self.rider_for(l, route, h.distance, h.speed);
                    f.leader = Some(lead);
                    f.rank = self.free_rank(lead);
                    let (d, lane) = self.place_of(&f, h.distance, h.speed);
                    f.distance = d;
                    f.lane = lane;
                    f
                }
                None => {
                    let (d, speed) = self.lobby_place(l, route);
                    let mut f = self.rider_for(l, route, d, speed);
                    f.lane = Self::own_line(&self.routes[route], &f);
                    f
                }
            };
            let p = self.routes[route].position(r.distance);
            r.away_m = (p.x - self.you_xy.0).hypot(p.y - self.you_xy.1);
            // A pacer's group you start in is there from the start; anyone else only where they can't be seen arriving.
            let starts_with_you = start && l.leader.is_some_and(|lead| Some(lead) == self.starts_with);
            let clear = if start { START_CLEAR_M } else { HIDE_M };
            if starts_with_you || r.away_m > clear {
                self.riders.push(r);
            }
        }
    }

    /// Riders whose ride is over log off once nobody can see them go.
    pub(super) fn log_off(&mut self) {
        let clock = self.clock;
        let gone: Vec<i64> =
            self.riders.iter().filter(|r| r.logs_off_at <= clock && !r.local && r.away_m > HIDE_M && !r.is_pacer()).map(|r| r.id).collect();
        for id in gone {
            // Their friends ride on alone, as they'd ride on after a goodbye.
            if self.riders.iter().any(|r| r.leader == Some(id) && (r.local || r.away_m <= HIDE_M)) {
                continue;
            }
            self.riders.retain(|r| r.id != id);
            for r in self.riders.iter_mut().filter(|r| r.leader == Some(id)) {
                r.leader = None;
            }
        }
    }
}
