//! The world's riders on your road: a rider (with anyone following them) riding the same road your way within
//! 300 m rides in the ride's group, moved by its full step, until they're 350 m off or their route and yours part
//! at the next junction. Riders join a group they catch and drop off it later, out of sight or on your road.

use super::{Habit, WorldRider, WorldRiders, onto, parts, project};
use crate::group::{GroupRide, GroupRider, Role};
use crate::partner::KG;
use crate::route::Route;

/// On your road within this far they ride in the ride's group; past the second they leave it.
pub const LOCAL_M: (f64, f64) = (300.0, 350.0);
/// A rider this close behind another on their route, and faster, may join them.
const CATCH_M: f64 = 12.0;
const SMALL_GROUP: usize = 4;

impl WorldRiders {
    /// Riders and their followers onto and off your road.
    pub(crate) fn local(&mut self, group: &mut GroupRide, route: &Route, your_d: f64) {
        let heads: Vec<usize> = (0..self.riders.len()).filter(|&k| self.riders[k].leader.is_none()).collect();
        for k in heads {
            let r = &self.riders[k];
            let own = &self.routes[r.route];
            if r.local {
                let d = group.rider(r.id).map_or(r.local_d, |g| g.distance);
                if (d - your_d).abs() > LOCAL_M.1 || parts(own, r.distance, route, d) {
                    self.leave_road(r.id, group, route);
                } else {
                    self.resync(group, route, r.id);
                }
            } else if r.away_m < LOCAL_M.1 + 100.0 {
                let Some(d) = onto(own, r.distance, route, your_d, LOCAL_M.0 + 20.0) else { continue };
                if (d - your_d).abs() <= LOCAL_M.0 && (route.is_loop || d >= 0.0) && !parts(own, r.distance, route, d) {
                    self.onto_road(r.id, d, group);
                }
            }
        }
    }

    /// A rider and those following them join the ride's group at `d` on your route.
    fn onto_road(&mut self, head: i64, d: f64, group: &mut GroupRide) {
        let Some(h) = self.find(head).cloned() else { return };
        let members: Vec<usize> = (0..self.riders.len()).filter(|&k| self.riders[k].id == head || self.riders[k].leader == Some(head)).collect();
        for k in members {
            let at = d + (self.riders[k].distance - h.distance);
            let rider = self.group_rider(&self.riders[k], &h, at);
            group.admit(rider);
            let r = &mut self.riders[k];
            r.local = true;
            r.local_d = at;
        }
    }

    /// A rider and those following them leave the ride's group, riding on along their own route from where they are.
    fn leave_road(&mut self, head: i64, group: &mut GroupRide, route: &Route) {
        // Where they are on their own route this very tick, not at the last second's resync.
        let routes = self.routes.clone();
        for r in self.riders.iter_mut().filter(|r| r.id == head || r.leader == Some(head)) {
            if let Some(g) = group.dismiss(r.id) {
                let p = route.position(g.distance);
                let (d, off) = project::nearest(&routes[r.route], p.x, p.y, r.distance, 30.0);
                if off < 2.0 {
                    r.distance = d;
                }
                r.speed = g.speed;
                r.lane = g.lane;
                r.lane_speed = g.lane_speed;
            }
            r.local = false;
        }
    }

    /// Their own route's distance kept on the spot they ride on yours, so leaving your road moves nobody.
    fn resync(&mut self, group: &GroupRide, route: &Route, head: i64) {
        for k in 0..self.riders.len() {
            let r = &self.riders[k];
            if !(r.local && (r.id == head || r.leader == Some(head))) {
                continue;
            }
            let Some(g) = group.rider(r.id) else { continue };
            let p = route.position(g.distance);
            let (d, off) = project::nearest(&self.routes[r.route], p.x, p.y, r.distance, 20.0);
            if off < 1.0 && (d - r.distance).abs() > 0.5 {
                self.riders[k].distance = d;
            }
        }
    }

    /// The ride's rider for world rider `r`, whose group's head is `head`, at `at` on your route.
    pub(crate) fn group_rider(&self, r: &WorldRider, head: &WorldRider, at: f64) -> GroupRider {
        let role = if r.is_pacer() {
            Role::PacePartner
        } else if r.leader.is_some() {
            Role::Group
        } else {
            Role::Solo
        };
        // Followers can hold their leader's pace whatever it takes; riders on their own hold their own W/kg.
        let ftp = match role {
            Role::PacePartner => r.watts_per_kg * KG / 0.72,
            Role::Group => r.kg * r.watts_per_kg.max(head.watts_per_kg / 0.62),
            _ => r.ftp(),
        };
        let route = &self.routes[r.route];
        let hold = (role != Role::Group).then(|| self.wants(r, route.smoothed_grade(r.distance, 30.0)));
        let mut g = GroupRider::new(r.id, &r.name, r.kg, ftp.round(), at, r.lane, role, 0.65, r.rank, 0.6, r.phase, hold);
        g.speed = r.speed;
        g.heard_speed = r.speed;
        g.power = r.power;
        g.lane_speed = r.lane_speed;
        g.leader = r.leader;
        g.country = Some(r.country.into());
        g
    }

    /// Riders on their own on your road hold what their habits want right now.
    pub(crate) fn hold(&mut self, group: &mut GroupRide) {
        for r in self.riders.iter().filter(|r| r.local && r.leader.is_none()) {
            let grade = self.routes[r.route].smoothed_grade(r.distance, 30.0);
            let wants = self.wants(r, grade);
            if let Some(g) = group.rider_mut(r.id) {
                g.hold_watts_per_kg = Some(wants);
            }
        }
    }

    /// Followers drop off when their time with the group is up; riders who catch a group may sit in with it. Out of
    /// sight it's at once; on your road the ride's group does it smoothly; in sight off your road it waits.
    pub(crate) fn come_and_go(&mut self, group: &mut GroupRide) {
        let clock = self.clock;
        for k in 0..self.riders.len() {
            let r = &self.riders[k];
            if r.leader.is_none() || r.stays_until > clock || !(r.local || r.away_m > super::HIDE_M) {
                continue;
            }
            let (id, local) = (r.id, r.local);
            self.riders[k].leader = None;
            self.riders[k].stays_until = f64::INFINITY;
            if local {
                let wants = self.wants(&self.riders[k], 0.0);
                let ftp = self.riders[k].ftp();
                if let Some(g) = group.rider_mut(id) {
                    g.role = Role::Solo;
                    g.leader = None;
                    g.ftp = ftp.round();
                    g.hold_watts_per_kg = Some(wants);
                }
            }
        }
        for k in 0..self.riders.len() {
            let r = &self.riders[k];
            if r.leader.is_some() || r.is_pacer() || r.habit == Habit::Hammer || !(r.local || r.away_m > super::HIDE_M) {
                continue;
            }
            if self.riders.iter().any(|o| o.leader == Some(r.id)) {
                continue;
            }
            let Some(head) = self.caught(k) else { continue };
            let h = &self.riders[head];
            if h.local != r.local || self.group_size(h.id) >= if h.is_pacer() { super::FOLLOWERS.1 } else { SMALL_GROUP - 1 } {
                continue;
            }
            // They sit in with a group no slower than they'd ride, and not one they'd ride away from.
            if r.watts_per_kg < h.watts_per_kg * 0.9 || r.watts_per_kg > h.watts_per_kg * 1.35 || self.random.double_closed(0.0, 1.0) > 0.3 {
                continue;
            }
            let (id, hid) = (r.id, h.id);
            let minutes = if r.habit == Habit::Hanger { self.random.double_closed(3.0, 15.0) } else { self.random.double_closed(10.0, 60.0) };
            let rank = self.free_rank(hid);
            let head_rider = self.riders[head].clone();
            let w = &mut self.riders[k];
            w.leader = Some(hid);
            w.rank = rank;
            w.stays_until = clock + minutes * 60.0;
            if w.local {
                let rider = self.group_rider(&self.riders[k], &head_rider, 0.0);
                if let Some(g) = group.rider_mut(id) {
                    g.role = Role::Group;
                    g.leader = Some(hid);
                    g.rank = rank;
                    g.ftp = rider.ftp;
                    g.hold_watts_per_kg = None;
                }
            }
        }
    }

    /// The head of the group rider `k` has caught on their route: someone just ahead of them, going slower.
    fn caught(&self, k: usize) -> Option<usize> {
        let r = &self.riders[k];
        let length = self.routes[r.route].length_m();
        let ahead = |o: &WorldRider| (o.distance - r.distance).rem_euclid(length.max(1.0));
        let near = (0..self.riders.len()).filter(|&j| j != k && self.riders[j].route == r.route).min_by(|&a, &b| ahead(&self.riders[a]).total_cmp(&ahead(&self.riders[b])))?;
        let o = &self.riders[near];
        if !(ahead(o) > 0.5 && ahead(o) < CATCH_M && o.speed < r.speed + 0.3) {
            return None;
        }
        let head = o.leader.map_or(Some(near), |l| self.riders.iter().position(|x| x.id == l))?;
        (self.riders[head].route == r.route).then_some(head)
    }
}
