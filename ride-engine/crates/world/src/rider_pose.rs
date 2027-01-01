//! Where a rider is drawn on the road and how much room the line leaves them (ZephyrKit `RiderPose`, the room
//! measured against `PavedRoads`, and `CorneringLean`'s curvature).

use crate::road::ROAD_HALF_WIDTH;
use crate::road_curve::PavedRoads;
use crate::route::Route;
use crate::swift::{remainder, smax, smin};
use std::f64::consts::PI;

/// Island metres and a heading counter-clockwise from east.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RiderPose {
    pub x: f64,
    pub y: f64,
    pub elevation_m: f64,
    pub heading: f64,
}

fn fmin(a: f32, b: f32) -> f32 {
    if b < a { b } else { a }
}

fn fmax(a: f32, b: f32) -> f32 {
    if b >= a { b } else { a }
}

impl Route {
    /// A rider's centre stays this far inside the paved edge: half a bike's bars and elbows, and a little air.
    pub const EDGE_MARGIN_M: f64 = 0.45;
    /// The most a rider turns from the road's line changing lanes.
    pub const MAX_STEER: f64 = 6.0 * PI / 180.0;
    pub const TURNAROUND_LEAD_M: f64 = 12.0;
    pub const TURNAROUND_RADIUS: f64 = 0.6;
    pub const ROOM_SPACING: f64 = 1.0;
    /// The tightest circle a rider's line takes round a corner, metres.
    pub const TIGHTEST_TURN_M: f64 = 4.0;
    /// A rider's line moves across by at most this much a metre along.
    pub const ROOM_SLOPE: f32 = 0.15;
    /// Room samples between the knots it's eased through: a line moves across over metres, never at one.
    pub const ROOM_EASE: i64 = 4;

    /// How sharply the road turns at `distance_m`, in 1/m (positive turning left), from its heading `span` metres either side.
    pub fn curvature(&self, distance_m: f64, span: f64) -> f64 {
        // Seen from where it's measured, so a gate's jump to another island reads as road carried straight on.
        let (ahead, behind) = (self.position_toward(distance_m, distance_m + span), self.position_toward(distance_m, distance_m - span));
        let turn = remainder(ahead.heading - behind.heading, 2.0 * PI);
        turn / (2.0 * span)
    }

    /// The narrowest the paved road is within a bike length or so of `distance_m`, as drawn (not eased).
    pub fn paved_half_width(&self, distance_m: f64) -> f64 {
        [-6.0, -3.0, 0.0, 3.0, 6.0]
            .iter()
            .map(|o| self.stretch(distance_m + o).map(|s| s.half_width).unwrap_or(ROAD_HALF_WIDTH))
            .reduce(smin)
            .unwrap()
    }

    /// The rider `lane` lane metres across at `distance_m`, as the worlds draw them: on the road's curve, offset square
    /// to it and kept on the tarmac, facing along it turned by their lane change's steer.
    pub fn rider_pose(&self, distance_m: f64, lane: f64, lane_speed: f64, speed: f64) -> RiderPose {
        self.rider_pose_across(distance_m, self.across(distance_m, lane), lane_speed, speed)
    }

    /// As `rider_pose`, `across` metres right of the road's middle rather than in a lane.
    pub fn rider_pose_across(&self, distance_m: f64, across: f64, lane_speed: f64, speed: f64) -> RiderPose {
        let edge = smax(0.0, self.paved_half_width(distance_m) - Self::EDGE_MARGIN_M);
        let d = self.wrap(distance_m);
        if let Some(&turn) = self.turnarounds_m.iter().find(|&&t| self.wrapped_gap(d, t).abs() < Self::turnaround_reach(edge)) {
            return self.turning_pose(d, turn, across, edge);
        }
        let here = self.position(distance_m);
        let steer = if speed > 0.5 { smin(Self::MAX_STEER, smax(-Self::MAX_STEER, lane_speed.atan2(speed))) } else { 0.0 };
        RiderPose { x: here.x + here.heading.sin() * across, y: here.y - here.heading.cos() * across, elevation_m: here.elevation_m, heading: here.heading - steer }
    }

    /// Metres right of the road's middle a rider in `lane` is drawn, kept on the tarmac and off a corner's tightest
    /// line; near a turnaround each line widens out so nobody pivots on the spot.
    pub fn across(&self, distance_m: f64, lane: f64) -> f64 {
        let edge = smax(0.0, self.paved_half_width(distance_m) - Self::EDGE_MARGIN_M);
        let room = self.room(distance_m).unwrap_or((edge, edge));
        let across = smin(room.1, smax(-room.0, lane - self.lane_shift(distance_m)));
        let (d, reach) = (self.wrap(distance_m), Self::turnaround_reach(edge));
        let Some(near) = self.turnarounds_m.iter().map(|&t| self.wrapped_gap(d, t).abs()).reduce(smin) else { return across };
        if !(near < reach + Self::TURNAROUND_LEAD_M) {
            return across;
        }
        let w = smin(1.0, smax(0.0, (reach + Self::TURNAROUND_LEAD_M - near) / Self::TURNAROUND_LEAD_M));
        let wide = (if across < 0.0 { -1.0 } else { 1.0 }) * smin(edge, smax(across.abs(), edge * Self::TURNAROUND_RADIUS));
        across + (wide - across) * w * w * (3.0 - 2.0 * w)
    }

    /// Signed metres from `turn` to `d`, the short way round a loop.
    pub fn wrapped_gap(&self, d: f64, turn: f64) -> f64 {
        if !self.is_loop {
            return d - turn;
        }
        remainder(d - turn, self.length_m())
    }

    /// Route metres either side of a turnaround its half circle takes, for the widest line.
    pub fn turnaround_reach(edge: f64) -> f64 {
        smax(1.0, edge) * PI / 2.0
    }

    /// Round a turnaround on a half circle about the road's middle, every line on its own radius.
    fn turning_pose(&self, d: f64, turn: f64, across: f64, edge: f64) -> RiderPose {
        let reach = Self::turnaround_reach(edge);
        let (end, heading) = (self.position(turn), self.position(turn - 2.0).heading);
        let (fx, fy, rx, ry) = (heading.cos(), heading.sin(), heading.sin(), -heading.cos());
        let (cx, cy) = (end.x - fx * reach, end.y - fy * reach);
        let phi = (self.wrapped_gap(d, turn) + reach) / (2.0 * reach) * PI;
        let radius = across.abs();
        let x = cx + rx * across * phi.cos() + fx * radius * phi.sin();
        let y = cy + ry * across * phi.cos() + fy * radius * phi.sin();
        let vx = -rx * across * phi.sin() + fx * radius * phi.cos();
        let vy = -ry * across * phi.sin() + fy * radius * phi.cos();
        let facing = if vx.hypot(vy) > 1e-6 { vy.atan2(vx) } else { heading + PI * smin(1.0, phi / PI) };
        RiderPose { x, y, elevation_m: self.position(d).elevation_m, heading: facing }
    }

    /// Room (left, right) of the line at `distance_m`, eased over `ROOM_EASE` samples at a time so a rider's line
    /// never steps or twitches across the road (the measurement's 10 cm steps flicker from metre to metre): each knot's
    /// room is the tightest of the samples on either side of it, so no point gets more than its own samples allow.
    /// None without measurements.
    pub fn room(&self, distance_m: f64) -> Option<(f64, f64)> {
        if self.room_right.is_empty() {
            return None;
        }
        let n = self.room_right.len() as i64;
        let ease = Self::ROOM_EASE;
        let u = self.wrap(distance_m) / Self::ROOM_SPACING / ease as f64;
        let knot = u.floor() as i64;
        let at = |k: i64| if self.is_loop { k.rem_euclid(n) as usize } else { k.clamp(0, n - 1) as usize };
        let tight = |room: &[f32], knot: i64| (knot * ease - ease..=knot * ease + ease).map(|k| room[at(k)]).fold(f32::INFINITY, fmin) as f64;
        let t = (u - u.floor()).clamp(0.0, 1.0);
        let t = t * t * (3.0 - 2.0 * t);
        let eased = |room: &[f32]| tight(room, knot) + (tight(room, knot + 1) - tight(room, knot)) * t;
        let (left, right) = (eased(&self.room_left), eased(&self.room_right));
        // Where the road's edge and the corner leave no line between them, the middle of what's left.
        Some(if -left <= right { (left, right) } else { ((left - right) / 2.0, (right - left) / 2.0) })
    }

    /// Measures the room either side of the line against the roads as drawn.
    pub fn measure_room(&mut self, paved: &PavedRoads) {
        let count = (self.length_m() / Self::ROOM_SPACING).floor() as usize + 1;
        let (mut right, mut left) = (vec![0f32; count], vec![0f32; count]);
        for k in 0..count {
            let d = k as f64 * Self::ROOM_SPACING;
            let here = self.position(d);
            let (nx, ny) = (here.heading.sin(), -here.heading.cos());
            let widest = smax(0.0, self.paved_half_width(d) - Self::EDGE_MARGIN_M);
            for side in [1.0, -1.0] {
                let mut s = widest;
                while s > 0.0 && paved.beyond(here.x + nx * s * side, here.y + ny * s * side) > -Self::EDGE_MARGIN_M {
                    s -= 0.1;
                }
                let v = smax(0.0, s) as f32;
                if side > 0.0 { right[k] = v } else { left[k] = v }
            }
            // Nobody rides a tighter circle than a bike turns; a turnaround's own half circle sees to itself, and a gate's
            // jump to another island is no bend.
            let turning = self.turnarounds_m.iter().any(|&t| self.wrapped_gap(d, t).abs() < Self::turnaround_reach(widest) + 3.0)
                || self.near_gate(d, 6.0);
            let mut bend = self.curvature(d - 2.0, 1.5);
            for o in [0.0, 2.0] {
                let c = self.curvature(d + o, 1.5);
                if bend.abs() < c.abs() {
                    bend = c;
                }
            }
            if !turning && bend.abs() > 1e-3 {
                let inside = (1.0 / bend.abs() - Self::TIGHTEST_TURN_M) as f32;
                if bend > 0.0 {
                    left[k] = fmin(left[k], fmax(inside, -right[k]));
                } else {
                    right[k] = fmin(right[k], fmax(inside, -left[k]));
                }
            }
        }
        // Inside a gate each side holds the room the road has where it meets it, so nothing eases toward the jump.
        if !self.portals_m.is_empty() {
            for side in [&mut right, &mut left] {
                let held = side.clone();
                for (k, v) in side.iter_mut().enumerate() {
                    let d = k as f64 * Self::ROOM_SPACING;
                    if let Some(g) = self.gate_at(d) {
                        let edge = if self.wrap(d) < g + crate::route::SPACING / 2.0 { g - Self::ROOM_SPACING } else { g + crate::route::SPACING + Self::ROOM_SPACING };
                        let j = (self.wrap(edge) / Self::ROOM_SPACING).round() as usize;
                        *v = held[j.min(held.len() - 1)];
                    }
                }
            }
        }
        self.room_right = eased(right, self.is_loop);
        self.room_left = eased(left, self.is_loop);
    }

    /// Whether a gate lies within `reach` metres either side of `d`.
    fn near_gate(&self, d: f64, reach: f64) -> bool {
        self.gate_at(d).is_some() || self.gate_between(d - reach - crate::route::SPACING, d + reach).is_some()
    }
}

/// Room that never opens or closes faster than `ROOM_SLOPE` a metre: each sample no more than its neighbours allow.
pub fn eased(room: Vec<f32>, is_loop: bool) -> Vec<f32> {
    let mut out = room;
    if out.len() <= 1 {
        return out;
    }
    let step = Route::ROOM_SLOPE * Route::ROOM_SPACING as f32;
    let n = out.len();
    for _ in 0..(if is_loop { 2 } else { 1 }) {
        for k in 1..n {
            out[k] = fmin(out[k], out[k - 1] + step);
        }
        if is_loop {
            out[0] = fmin(out[0], out[n - 1] + step);
        }
        for k in (0..n - 1).rev() {
            out[k] = fmin(out[k], out[k + 1] + step);
        }
        if is_loop {
            out[n - 1] = fmin(out[n - 1], out[0] + step);
        }
    }
    out
}
