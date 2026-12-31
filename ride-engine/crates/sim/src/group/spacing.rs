//! Riders kept on the drawn tarmac and their bikes kept apart (ZephyrKit `GroupRide+Spacing.swift` and the lanes of
//! `RiderPose.swift`).

use super::{COAST_GRADE, GroupRide, LANE_RANGE};
use crate::drafting::BIKE_LENGTH_M;
use crate::route::Route;
use std::collections::HashMap;
use world::rider_pose::RiderPose;

/// A bike's footprint as drawn: wheel to wheel, and bar end to bar end with the rider's elbows.
pub const FOOTPRINT_LENGTH_M: f64 = BIKE_LENGTH_M;
pub const FOOTPRINT_WIDTH_M: f64 = 0.5;
/// The least air between two footprints.
pub const FOOTPRINT_CLEAR_M: f64 = 0.1;

/// The lanes riders steer within at `distance`, in lane metres: the right half of the road, inside its paved edge.
pub fn lanes(route: &Route, distance: f64) -> (f64, f64) {
    let (shift, edge) = (route.lane_shift(distance), route.paved_half_width(distance) - Route::EDGE_MARGIN_M);
    let (left, right) = route.room(distance).unwrap_or((edge, edge));
    let upper = LANE_RANGE.1.min(shift + right);
    let lower = upper.min(LANE_RANGE.0.max(shift - left));
    (lower, upper)
}

/// The lanes open all the way from `distance` to `ahead` metres on, for a line to steer onto early.
pub fn lanes_ahead(route: &Route, distance: f64, ahead: f64) -> (f64, f64) {
    let (mut lower, mut upper) = (f64::NEG_INFINITY, f64::INFINITY);
    for d in world::road_builder::stride_through(distance, distance + ahead, 2.0) {
        let open = lanes(route, d);
        lower = lower.max(open.0);
        upper = upper.min(open.1);
    }
    (lower.min(upper), upper)
}

/// The air between two footprints along the axis that separates them best; negative where they overlap.
pub fn footprint_gap(a: &RiderPose, b: &RiderPose) -> f64 {
    let (l, w) = (FOOTPRINT_LENGTH_M / 2.0, FOOTPRINT_WIDTH_M / 2.0);
    let (fa, fb) = ((a.heading.cos(), a.heading.sin()), (b.heading.cos(), b.heading.sin()));
    let mut best = f64::NEG_INFINITY;
    for axis in [fa, (-fa.1, fa.0), fb, (-fb.1, fb.0)] {
        // Each box's centre and half-extent along the axis.
        let span = |p: &RiderPose, f: (f64, f64)| {
            let centre = p.x * axis.0 + p.y * axis.1;
            let along = (f.0 * axis.0 + f.1 * axis.1).abs();
            let across = (-f.1 * axis.0 + f.0 * axis.1).abs();
            (centre, l * along + w * across)
        };
        let (sa, sb) = (span(a, fa), span(b, fb));
        let gap = (sa.0 - sb.0).abs() - sa.1 - sb.1;
        if gap >= best {
            best = gap;
        }
    }
    best
}

impl GroupRide {
    /// The group as first posed on `route`, before it has ridden a step: every line on the tarmac, no two bikes touching.
    pub fn settle(&mut self, route: &Route) {
        for k in 0..self.riders.len() {
            if self.riders[k].is_on_road {
                let open = lanes(route, self.riders[k].distance);
                self.riders[k].lane = open.1.min(open.0.max(self.riders[k].lane));
            }
        }
        // Riders squeezed into one line can be pushed onto a wheel already passed, so it runs until nobody moves.
        for _ in 0..6 {
            let before: Vec<f64> = self.riders.iter().map(|r| r.distance).collect();
            self.keep_wheels_apart(route);
            if self.riders.iter().zip(&before).all(|(r, d)| r.distance == *d) {
                break;
            }
        }
    }

    /// No two bikes overlap as drawn: behind you each rider drops back off whoever they'd touch, and since you can't
    /// be held, those ahead of you move up off whoever's behind them.
    /// Riders rolling out together move in step, so they're left as they lined up.
    pub(crate) fn keep_wheels_apart(&mut self, route: &Route) {
        // Riders over a race's line are out of it: nobody is held behind them.
        let mut order: Vec<usize> =
            (0..self.riders.len()).filter(|&k| self.riders[k].is_on_road && !self.has_finished(self.riders[k].id)).collect();
        order.sort_by(|&a, &b| self.riders[a].distance.partial_cmp(&self.riders[b].distance).unwrap());
        let at = order.iter().position(|&k| k == 0).unwrap_or(order.len());
        let reach = FOOTPRINT_LENGTH_M * 4.0;
        // Centres further apart than the footprints' diagonals and the air can't touch.
        let near = FOOTPRINT_LENGTH_M.hypot(FOOTPRINT_WIDTH_M) + FOOTPRINT_CLEAR_M;
        let mut poses: HashMap<usize, RiderPose> = HashMap::new();
        let touching = |riders: &[super::GroupRider], poses: &mut HashMap<usize, RiderPose>, a: usize, b: usize| {
            let mut pose = |k: usize| {
                *poses.entry(k).or_insert_with(|| {
                    let r = &riders[k];
                    route.rider_pose(r.distance, r.lane, r.lane_speed, r.speed)
                })
            };
            let (p, q) = (pose(a), pose(b));
            (p.x - q.x).hypot(p.y - q.y) < near && footprint_gap(&p, &q) < FOOTPRINT_CLEAR_M
        };
        for p in (0..at).rev() {
            let k = order[p];
            // Sitting in down a descent they brake to the wheel's speed rather than pedal back up to it.
            let brakes = route.smoothed_grade(self.riders[k].distance, 30.0) < COAST_GRADE;
            for &o in &order[p + 1..] {
                if !(self.riders[o].distance - self.riders[k].distance < reach) {
                    break;
                }
                if self.rolls_out(k) && self.rolls_out(o) {
                    continue;
                }
                if touching(&self.riders, &mut poses, k, o) {
                    self.riders[k].distance -= clearance(|d| {
                        self.riders[k].distance -= d;
                        poses.remove(&k);
                        let t = touching(&self.riders, &mut poses, k, o);
                        self.riders[k].distance += d;
                        poses.remove(&k);
                        t
                    });
                    if brakes {
                        self.riders[k].speed = self.riders[k].speed.min(self.riders[o].speed);
                    }
                    poses.remove(&k);
                }
            }
        }
        for q in (at + 1)..order.len().max(at + 1) {
            let k = order[q];
            for p in (0..q).rev() {
                if !(self.riders[k].distance - self.riders[order[p]].distance < reach) {
                    break;
                }
                if self.rolls_out(k) && self.rolls_out(order[p]) {
                    continue;
                }
                if touching(&self.riders, &mut poses, order[p], k) {
                    let o = order[p];
                    self.riders[k].distance += clearance(|d| {
                        self.riders[k].distance += d;
                        poses.remove(&k);
                        let t = touching(&self.riders, &mut poses, o, k);
                        self.riders[k].distance -= d;
                        poses.remove(&k);
                        t
                    });
                    // Moved on by another rider they ride at their speed; you ride past, so you only nudge them.
                    if o != 0 {
                        self.riders[k].speed = self.riders[k].speed.max(self.riders[o].speed);
                    }
                    poses.remove(&k);
                }
            }
        }
    }
}

/// The least push (metres, to a few millimetres) that leaves a rider clear, `touching_after(d)` telling whether they
/// still touch pushed `d`, and a few centimetres' air: about the overlap, so a rider riding into a wheel is held off it
/// rather than knocked back.
fn clearance(mut touching_after: impl FnMut(f64) -> bool) -> f64 {
    const AIR: f64 = 0.05;
    const STEP: f64 = 0.2;
    let mut clear = STEP;
    while clear < STEP * 16.0 && touching_after(clear) {
        clear += STEP;
    }
    let mut touching = clear - STEP;
    for _ in 0..6 {
        let mid = (touching + clear) / 2.0;
        if touching_after(mid) { touching = mid } else { clear = mid }
    }
    clear + AIR
}
