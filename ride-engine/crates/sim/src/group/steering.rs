//! Where riders sit across the road and how they steer (ZephyrKit `Ride/GroupRide+Steering.swift`).

use super::{spacing, GroupRide, GroupRider, LANE_RANGE, MAX_LANE_SPEED, Role, SHOULDER_M, first_min_by};
use crate::drafting::BIKE_LENGTH_M;
use crate::route::Route;

/// Where a group rides across the road, in lane metres: two abreast where it's wide enough, single file otherwise.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct LaneBand {
    pub left: f64,
    pub right: f64,
}

impl LaneBand {
    pub fn abreast(&self) -> i64 {
        if self.right - self.left > 0.1 { 2 } else { 1 }
    }

    pub fn middle(&self) -> f64 {
        (self.left + self.right) / 2.0
    }
}

pub const TWO_ABREAST_HALF_WIDTH_M: f64 = 2.6;
pub const PAIR_SPACING_M: f64 = 0.9;
/// A doubletrack's ruts either side of its centre, metres.
pub const RUT_M: f64 = 0.8;
pub const ROW_M: f64 = 2.4;
pub const LOOKAHEAD_S: f64 = 2.5;
pub const LOOKAHEAD_MIN_M: f64 = 10.0;
pub const FOLLOW_SIDE_M: f64 = 0.6;
pub const SOLO_OFFSET_M: f64 = 1.0;
pub const ALONGSIDE_M: f64 = 1.5;
pub const LANE_ACCEL: f64 = 1.0;

/// The band at `distance`, narrowed to what the road `ahead` metres on allows.
pub fn band(route: &Route, distance: f64, ahead: f64) -> LaneBand {
    let half_width = route.half_width(distance).min(route.half_width(distance + ahead));
    let shift = route.lane_shift(distance);
    // A doubletrack's pair rides its two ruts; a narrow track files down its one line.
    let track = route.track(distance).max(route.track(distance + ahead));
    if track == crate::surface::TRACK_NARROW {
        return LaneBand { left: shift, right: shift };
    }
    if track == crate::surface::TRACK_DOUBLE && route.track(distance) == route.track(distance + ahead) {
        return LaneBand { left: shift - RUT_M, right: shift + RUT_M };
    }
    if half_width >= TWO_ABREAST_HALF_WIDTH_M {
        // On a main road the pair rides the cycle lane; on a lane, the middle of its right half.
        let middle = 3.4f64.min(half_width - 1.1) + shift;
        return LaneBand { left: middle - PAIR_SPACING_M / 2.0, right: middle + PAIR_SPACING_M / 2.0 };
    }
    let line = half_width * 0.45 + shift;
    LaneBand { left: line, right: line }
}

/// A formation place round `anchor`; rows stretch out by up to 150% on climbs.
pub fn place(rank: i64, band: LaneBand, anchor: f64, stretch: f64) -> (f64, f64) {
    if band.abreast() != 2 {
        return (anchor + rank as f64 * ROW_M * stretch, band.middle());
    }
    let m = rank.abs();
    let row = pair_row(rank);
    let right = if rank > 0 { m % 2 == 1 } else { m % 2 == 0 };
    (anchor + row as f64 * ROW_M * stretch, if right { band.right } else { band.left })
}

/// The row of a place two abreast: 1 for the pair in front of you, 0 beside you, −1 behind.
pub fn pair_row(rank: i64) -> i64 {
    if rank > 0 { (rank + 1) / 2 } else { -(rank.abs() / 2) }
}

impl GroupRide {
    /// Towards their place or their own line, onto a wheel; out round a wheel they're closing on; away from anyone alongside.
    pub(crate) fn steer(&mut self, k: usize, all: &[GroupRider], route: &Route, dt: f64) {
        let rider = &all[k];
        if !rider.is_on_road {
            return;
        }
        let band = band(route, rider.distance, LOOKAHEAD_MIN_M.max(rider.speed * LOOKAHEAD_S));
        let lanes = spacing::lanes(route, rider.distance);
        let (place_lane, formation) = self.lines(rider, band, lanes, all);
        let mut goal = formation.unwrap_or(band.right);
        let ahead: Vec<&GroupRider> = all
            .iter()
            .filter(|o| {
                o.is_on_road
                    && o.id != rider.id
                    && o.distance - rider.distance > BIKE_LENGTH_M + 0.1
                    && o.distance - rider.distance < super::FOLLOW_M
            })
            .collect();
        // Out of formation riders (you included) tuck in behind a wheel in their line.
        if formation.is_none() {
            if let Some(wheel) = first_min_by(
                ahead.iter().filter(|o| (o.lane - rider.lane).abs() < FOLLOW_SIDE_M),
                |a, b| a.distance < b.distance,
            ) {
                goal = wheel.lane;
            }
        }
        let behind_place = place_lane.is_some()
            && self.place_round_you(rider, band, self.anchor_of(rider, all).distance, 1.0).0 > rider.distance + 1.0;
        let wants_past = |wheel: &GroupRider| -> bool {
            // You stay on a wheel until you'd run into it; the bots go round when they need to.
            if rider.is_you() {
                return rider.speed > wheel.speed + 0.3 && wheel.distance - rider.distance < BIKE_LENGTH_M + 0.6;
            }
            if band.abreast() == 1 && place_lane.is_some() {
                return rider.blocked_s > 1.0;
            }
            rider.speed > wheel.speed + 0.2 || behind_place || rider.blocked_s > 0.3
        };
        let passing = rider.passing_id.and_then(|id| all.iter().find(|o| o.id == id)).filter(|w| {
            w.is_on_road
                && wants_past(w)
                && w.distance > rider.distance - 0.5
                && w.distance - rider.distance < BIKE_LENGTH_M + 1.5
        });
        if passing.is_some() {
            goal = rider.passing_lane;
        } else if let Some(wheel) = first_min_by(
            ahead.iter().filter(|o| (o.lane - goal).abs() < SHOULDER_M + 0.1 && o.distance - rider.distance < BIKE_LENGTH_M + 1.2),
            |a, b| a.distance < b.distance,
        )
        .filter(|w| wants_past(w))
        {
            let room = |lane: f64| {
                all.iter()
                    .filter(|o| o.is_on_road && o.id != rider.id && (o.distance - rider.distance).abs() < 3.0)
                    .map(|o| (o.lane - lane).abs())
                    .reduce(f64::min)
                    .unwrap_or(9.0)
            };
            let left = wheel.lane - SHOULDER_M - 0.15;
            let right = wheel.lane + SHOULDER_M + 0.15;
            let open = |v: f64| v >= lanes.0 && v <= lanes.1;
            let (left_ok, right_ok) = (open(left), open(right));
            goal = if right_ok && (!left_ok || room(right) >= room(left)) { right } else { left };
            self.riders[k].passing_id = Some(wheel.id);
            self.riders[k].passing_lane = goal;
        } else {
            self.riders[k].passing_id = None;
        }
        // Dropping back to a place behind yours, they go round you rather than through your line.
        if let (Some(_), Some(line)) = (place_lane, self.your_place_lane(band)) {
            let you = &all[0];
            let ahead_of_you = rider.distance - you.distance;
            let anchor = self.anchor_of(rider, all).distance;
            if you.is_on_road
                && ahead_of_you < BIKE_LENGTH_M + 2.0
                && ahead_of_you > -BIKE_LENGTH_M
                && (line - goal).abs() < SHOULDER_M + 0.1
                && self.place_round_you(rider, band, anchor, 1.0).0 < rider.distance - 1.0
            {
                let (left, right) = (line - SHOULDER_M - 0.15, line + SHOULDER_M + 0.15);
                goal = if right <= lanes.1 && (left < lanes.0 || rider.lane >= line) { right } else { left };
            }
        }
        let mut push = 0.0;
        for other in all {
            if !other.is_on_road || other.id == rider.id || (other.distance - rider.distance).abs() >= ALONGSIDE_M {
                continue;
            }
            let apart = rider.lane - other.lane;
            // Never steer into someone alongside; the pace partner's group makes room for them instead.
            if rider.is_pace_partner() && other.role == Role::Group {
                continue;
            }
            goal = if apart < 0.0 { goal.min(other.lane - SHOULDER_M) } else { goal.max(other.lane + SHOULDER_M) };
            // Bots make room for you; you only keep clear of them.
            if rider.is_you() || apart.abs() >= SHOULDER_M {
                continue;
            }
            let away = if apart == 0.0 {
                if rider.id < other.id { -1.0 } else { 1.0 }
            } else if apart > 0.0 {
                1.0
            } else {
                -1.0
            };
            push += (SHOULDER_M - apart.abs()) * away * 3.0;
        }
        // Onto a line the road ahead leaves room for: out of a tight corner's inside, in from a narrowing edge.
        let open = spacing::lanes_ahead(route, rider.distance, LOOKAHEAD_MIN_M.max(rider.speed * LOOKAHEAD_S));
        goal = open.1.min(open.0.max(goal));
        let wanted = MAX_LANE_SPEED.min((-MAX_LANE_SPEED).max((goal - rider.lane) * 1.0));
        let change = (LANE_ACCEL * dt).min((-LANE_ACCEL * dt).max(wanted - rider.lane_speed));
        self.riders[k].lane_speed = rider.lane_speed + change;
        let velocity = (MAX_LANE_SPEED * 1.5).min((-MAX_LANE_SPEED * 1.5).max(self.riders[k].lane_speed + push));
        // Lanes change only at their gentle rate; where the road squeezes faster than that, the pose keeps them on it.
        self.riders[k].lane = LANE_RANGE.1.min(LANE_RANGE.0.max(rider.lane + velocity * dt));
    }

    /// A rider's formation lane, and the line they ride by choice: that lane, or a solo rider's or pace partner's own.
    fn lines(&self, rider: &GroupRider, band: LaneBand, lanes: (f64, f64), all: &[GroupRider]) -> (Option<f64>, Option<f64>) {
        let own_line = if rider.role == Role::Solo {
            Some((lanes.0 + 0.1).max(band.left - SOLO_OFFSET_M))
        } else if rider.is_pace_partner() {
            Some(band.right)
        } else if rider.is_you() {
            self.your_place_lane(band)
        } else {
            None
        };
        let place_lane = self.formation_lane(rider, band, all);
        (place_lane, place_lane.or(own_line))
    }

    /// The line rider `k` would settle on with nobody in their way, as steering aims them.
    pub(crate) fn settled_lane(&self, k: usize, route: &Route) -> f64 {
        let rider = &self.riders[k];
        let ahead = LOOKAHEAD_MIN_M.max(rider.speed * LOOKAHEAD_S);
        let band = band(route, rider.distance, ahead);
        let goal = self.lines(rider, band, spacing::lanes(route, rider.distance), &self.riders).1.unwrap_or(band.right);
        let open = spacing::lanes_ahead(route, rider.distance, ahead);
        LANE_RANGE.1.min(LANE_RANGE.0.max(open.1.min(open.0.max(goal))))
    }

    /// A group rider's line in the formation while they ride with the group, nudged by their own habits.
    pub(crate) fn formation_lane(&self, rider: &GroupRider, band: LaneBand, all: &[GroupRider]) -> Option<f64> {
        if rider.role != Role::Group || rider.is_away() || !self.in_touch(rider, all) {
            return None;
        }
        let anchor = self.anchor_of(rider, all);
        Some(self.place_round_you(rider, band, anchor.distance, 1.0).1 + 0.08 * (self.time * 0.05 + rider.phase).sin())
    }

    pub(crate) fn in_touch(&self, rider: &GroupRider, all: &[GroupRider]) -> bool {
        !rider.is_leaving() && (self.anchor_of(rider, all).distance - rider.distance).abs() < super::CONTACT_M
    }
}
