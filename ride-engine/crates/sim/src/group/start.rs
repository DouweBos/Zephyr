//! How a group ride starts: everyone already in their place and line across the road, and the bunch rolling out at
//! the pace of the rider it rides round until that pace settles, so nobody is left standing while you ride away.

use super::steering::{self, LOOKAHEAD_MIN_M, place};
use super::{GroupRide, LANE_RANGE, Role, spacing};
use crate::physics::RidePhysics;
use crate::route::Route;

/// The roll-out ends once the anchor is moving faster than this and gaining less than `SETTLED_GAIN` in a second.
pub const ROLL_OUT_MOVING: f64 = 2.0;
pub const SETTLED_GAIN: f64 = 0.25;

/// How far behind and ahead of the start the bunch lines up, its lookahead included.
const BUNCH_BEHIND_M: f64 = 12.0;
const BUNCH_AHEAD_M: f64 = 20.0;
/// How far on a start may move to find the room.
const START_SEARCH_M: f64 = 100.0;

/// Where a ride starting at `at` lines up: there, or a little on where a corner or junction leaves room for the
/// group's formation, so it doesn't begin squeezed into one file.
pub fn open_start(route: &Route, at: f64) -> f64 {
    let fits = |d: f64| {
        world::road_builder::stride_through(d - BUNCH_BEHIND_M, d + BUNCH_AHEAD_M, 2.0).into_iter().all(|x| {
            let (lo, hi) = spacing::lanes(route, x);
            let band = steering::band(route, x, 0.0);
            lo <= band.left.max(LANE_RANGE.0) + 0.05 && hi >= band.right.min(LANE_RANGE.1) - 0.05
        })
    };
    let last = if route.is_loop { at + START_SEARCH_M } else { (at + START_SEARCH_M).min(route.length_m() - BUNCH_AHEAD_M) };
    let mut d = at;
    while d <= last {
        if fits(d) {
            return d;
        }
        d += 5.0;
    }
    at
}

/// The bunch riding at its anchor's speed while it gets going.
#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) struct RollOut {
    pub(super) anchor_m: f64,
    anchor_speed: f64,
    /// The anchor's speed at the last whole second.
    second_speed: f64,
}

impl GroupRide {
    /// Before the first pedal stroke: the group's riders in their formation places round the anchor (a race's pen
    /// keeps its own), everyone on the line they'd steer for, and the roll-out begun.
    pub fn line_up(&mut self, route: &Route) {
        let anchor = self.anchor_index();
        let at = self.riders[anchor].distance;
        let race = self.run.as_ref().is_some_and(|r| r.is_race());
        if !race {
            let steep = (route.smoothed_grade(at, 30.0) / 0.08).clamp(0.0, 1.0);
            let band = steering::band(route, at, LOOKAHEAD_MIN_M);
            for k in 1..self.riders.len() {
                let r = &self.riders[k];
                if k != anchor && r.role == Role::Group && r.is_on_road {
                    // The same small stagger the place they hold carries.
                    let drift = 0.4 * (self.time * 0.03 + r.phase).sin();
                    self.riders[k].distance = place(r.rank, band, at, 1.0 + 1.5 * steep).0 + drift;
                }
            }
            if !self.is_loop {
                let rearmost = self.riders.iter().filter(|r| r.is_on_road).map(|r| r.distance).fold(f64::INFINITY, f64::min);
                if rearmost < 0.0 {
                    for r in self.riders.iter_mut().skip(1) {
                        r.distance -= rearmost;
                    }
                }
            }
            for k in 0..self.riders.len() {
                if self.riders[k].is_on_road {
                    self.riders[k].lane = self.settled_lane(k, route);
                }
            }
        }
        self.settle(route);
        let a = &self.riders[anchor];
        self.roll_out = Some(RollOut { anchor_m: a.distance, anchor_speed: a.speed, second_speed: a.speed });
    }

    pub fn is_rolling_out(&self) -> bool {
        self.roll_out.is_some()
    }

    /// Rider `k` rolls out with the anchor rather than riding their own way to their place.
    pub(crate) fn rolls_out(&self, k: usize) -> bool {
        let r = &self.riders[k];
        self.roll_out.is_some()
            && k != self.anchor_index()
            && r.role == Role::Group
            && r.is_on_road
            && !r.is_away()
            && self.in_touch(r, &self.riders)
    }

    /// Moves the rolling-out riders on as far as the anchor went this step, at its speed and the power that takes.
    pub(crate) fn roll_on(&mut self, route: &Route, dt: f64) {
        let Some(mut roll) = self.roll_out else { return };
        let a = self.riders[self.anchor_index()].clone();
        let (moved, gain) = (a.distance - roll.anchor_m, (a.speed - roll.anchor_speed) / dt.max(1e-6));
        for k in 1..self.riders.len() {
            if !self.rolls_out(k) {
                continue;
            }
            let r = &mut self.riders[k];
            let physics = RidePhysics::new(r.kg);
            let grade = route.smoothed_grade(r.distance, 30.0);
            r.distance += moved;
            r.speed = a.speed;
            r.heard_speed = a.speed;
            r.power = (physics.steady_power(a.speed, grade, r.draft) + (physics.mass_kg() + 1.0) * gain * a.speed).clamp(0.0, r.ftp * super::SURGE_SHARE);
        }
        roll.anchor_m = a.distance;
        roll.anchor_speed = a.speed;
        self.roll_out = Some(roll);
    }

    /// Once a second: the roll-out is over once the anchor is moving and its speed has settled (at its held speed, if it holds one).
    pub(crate) fn end_roll_out(&mut self) {
        let Some(mut roll) = self.roll_out else { return };
        let anchor = &self.riders[self.anchor_index()];
        let speed = anchor.speed;
        // Still riding up to a held speed it hasn't settled, however slowly it gains near the top.
        let short = anchor.hold_speed.is_some_and(|held| speed < held - 0.5);
        if speed > ROLL_OUT_MOVING && speed - roll.second_speed < SETTLED_GAIN && !short {
            self.roll_out = None;
            return;
        }
        roll.second_speed = speed;
        self.roll_out = Some(roll);
    }
}
