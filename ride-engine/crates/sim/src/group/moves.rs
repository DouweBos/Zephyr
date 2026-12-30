//! Riders joining and leaving at junctions, and the free ride's attacks, sprints and breakaway
//! (ZephyrKit `Ride/GroupRide+Moves.swift`).

use super::steering::band;
use super::{GroupRide, Move, RESERVE_J, Role, sort_by_less};
use crate::rng::SeededRandom;
use crate::route::Route;
use crate::surface::SegmentKind;

const JOIN_AHEAD_M: (f64, f64) = (120.0, 450.0);
const FALLBACK_JUNCTION_M: f64 = 3000.0;
const LEAVE_CLEAR_M: f64 = 40.0;
const SIT_UP_M: f64 = 300.0;
const ATTACK_GRADE: f64 = 0.045;
const ATTACK_CHANCE: f64 = 0.05;
const ATTACK_GAP_S: f64 = 150.0;
pub(crate) const SPRINT_CHANCE: f64 = 0.5;
pub(crate) const SPRINT_S: f64 = 14.0;
const BREAKAWAY_S: (f64, f64) = (240.0, 420.0);

impl GroupRide {
    /// The same draw for the same rider at the same moment: a deterministic share in 0..<1.
    pub(crate) fn roll(&self, id: i64, tick: i64, salt: u64) -> f64 {
        let mut random =
            SeededRandom::new(self.seed.wrapping_mul(0x9E37_79B9) ^ ((id as u64) << 40) ^ ((tick as u64) << 8) ^ salt);
        (random.next_u64() >> 11) as f64 / (1u64 << 53) as f64
    }

    /// Junctions in route metres within reach of `distance`: this lap's and the next round a loop.
    pub(crate) fn junctions(&self, route: &Route, distance: f64) -> Vec<f64> {
        let marks: Vec<f64> = if route.junctions_m.is_empty() {
            let mut out = vec![];
            let mut k = 1.0;
            while FALLBACK_JUNCTION_M * k < route.length_m() {
                out.push(FALLBACK_JUNCTION_M * k);
                k += 1.0;
            }
            out
        } else {
            route.junctions_m.clone()
        };
        if !self.is_loop || route.length_m() <= 0.0 {
            return marks;
        }
        let base = (distance / route.length_m()).floor() * route.length_m();
        marks.iter().map(|m| base + m).chain(marks.iter().map(|m| base + route.length_m() + m)).collect()
    }

    /// Once a second: joiners turn onto the road at a junction ahead, leavers turn off at the next one they reach.
    pub(crate) fn come_and_go(&mut self, route: &Route) {
        let anchor = self.riders[self.anchor_index()].clone();
        for k in 1..self.riders.len() {
            let rider = self.riders[k].clone();
            if !rider.is_on_road && rider.joins_after.is_some_and(|after| self.time >= after) {
                let ahead = self.junctions(route, anchor.distance).into_iter().find(|&j| {
                    let d = j - anchor.distance;
                    d >= JOIN_AHEAD_M.0 && d <= JOIN_AHEAD_M.1 && (self.is_loop || j <= route.length_m())
                });
                let Some(ahead) = ahead else { continue };
                self.riders[k].is_on_road = true;
                self.riders[k].joins_after = None;
                let rank = self.free_rank();
                let r = &mut self.riders[k];
                r.rank = rank;
                r.distance = ahead;
                r.speed = anchor.speed * 0.85;
                r.heard_speed = anchor.speed;
                r.power = rider.ftp * rider.pace;
                r.lane = band(route, ahead, 0.0).right;
                // One at a time, so two joiners never turn onto the road in the same spot.
                return;
            } else if rider.is_on_road && rider.leaves_after.is_some_and(|after| self.time >= after) {
                let marks = self.junctions(route, rider.distance);
                if !rider.sits_up && marks.iter().any(|m| (0.0..=SIT_UP_M).contains(&(m - rider.distance))) {
                    self.riders[k].sits_up = true;
                } else if rider.sits_up
                    && (rider.distance - self.riders[0].distance).abs() > LEAVE_CLEAR_M
                    && marks.iter().any(|&m| m <= rider.distance && rider.distance - m < rider.speed.max(1.0) * 1.05)
                {
                    let r = &mut self.riders[k];
                    r.is_on_road = false;
                    r.leaves_after = None;
                    r.sits_up = false;
                    r.mv = Move::None;
                }
            }
        }
    }

    /// Once a second in a free ride: moves run out, strong riders attack climbs, sprint for the line, and once a ride a
    /// couple go up the road.
    pub(crate) fn make_moves(&mut self, route: &Route) {
        let time = self.time;
        let tick = time as i64;
        let your_wkg = self.you().ftp / self.you().kg.max(1.0);
        for r in self.riders.iter_mut().skip(1) {
            r.mv = match r.mv {
                Move::Attack(until) if until <= time => Move::Spent(time + 40.0),
                Move::Sprint(until) if until <= time => Move::None,
                Move::Breakaway(until) if until <= time => Move::Spent(time + 90.0),
                Move::Spent(until) if until <= time => Move::None,
                m => m,
            };
        }
        let ready: Vec<usize> = (1..self.riders.len())
            .filter(|&i| {
                let r = &self.riders[i];
                r.role == Role::Group && r.is_on_road && r.mv == Move::None && self.in_touch(r, &self.riders)
            })
            .collect();
        if time >= self.next_move_at && !self.riders.iter().any(|r| matches!(r.mv, Move::Attack(_))) {
            for &k in &ready {
                let r = &self.riders[k];
                if r.ftp / r.kg >= your_wkg * 0.97
                    && r.reserve >= RESERVE_J * 0.9
                    && route.smoothed_grade(r.distance, 60.0) >= ATTACK_GRADE
                    && self.roll(r.id, tick, 1) < ATTACK_CHANCE
                {
                    self.riders[k].mv = Move::Attack(time + 20.0 + self.roll(r.id, tick, 2) * 25.0);
                    self.next_move_at = time + ATTACK_GAP_S;
                    break;
                }
            }
        }
        for (index, sprint) in route.segments.iter().enumerate() {
            if sprint.segment.kind != SegmentKind::Sprint {
                continue;
            }
            for &k in &ready {
                let r = &self.riders[k];
                if !(r.mv == Move::None && r.reserve >= RESERVE_J * 0.5) {
                    continue;
                }
                let lap = if self.is_loop && route.length_m() > 0.0 { (r.distance / route.length_m()).floor() } else { 0.0 };
                let into = r.distance - lap * route.length_m();
                if !(into > sprint.end_m - 300.0 && into < sprint.end_m - 150.0) {
                    continue;
                }
                if self.roll(r.id, lap as i64 * 100 + index as i64, 3) < SPRINT_CHANCE {
                    self.riders[k].mv = Move::Sprint(time + SPRINT_S);
                }
            }
        }
        if !self.breakaway_gone
            && time >= self.breakaway_at
            && ready.len() >= 3
            && route.smoothed_grade(self.you().distance, 200.0).abs() < 0.025
        {
            let you = self.you().distance;
            let mut strongest: Vec<usize> = ready
                .iter()
                .copied()
                .filter(|&i| {
                    let r = &self.riders[i];
                    r.mv == Move::None && r.ftp / r.kg >= your_wkg * 0.97 && r.reserve >= RESERVE_J * 0.6 && r.distance >= you - 5.0
                })
                .collect();
            sort_by_less(&mut strongest, |&a, &b| {
                self.riders[a].ftp / self.riders[a].kg > self.riders[b].ftp / self.riders[b].kg
            });
            let until = time + BREAKAWAY_S.0 + self.roll(0, tick, 4) * (BREAKAWAY_S.1 - BREAKAWAY_S.0);
            let count = if self.roll(0, tick, 5) < 0.5 { 1 } else { 2 };
            for &k in strongest.iter().take(count) {
                self.riders[k].mv = Move::Breakaway(until);
            }
            self.breakaway_gone = true;
        }
    }
}
