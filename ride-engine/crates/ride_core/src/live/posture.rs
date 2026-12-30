//! How a rider sits the bike: out of the saddle on climbs and in sprints, and leaning into bends (ZephyrKit
//! `Ride/SaddlePosture.swift`, `Ride/CorneringLean.swift`).

use sim::route::Route;
use std::f64::consts::PI;

/// How sharply the road turns at `distance_m`, in 1/m (positive turning left), from its heading `span` metres either side.
pub fn curvature(route: &Route, distance_m: f64, span: f64) -> f64 {
    let turn = sim::rng::remainder(route.position(distance_m + span).heading - route.position(distance_m - span).heading, 2.0 * PI);
    turn / (2.0 * span)
}

/// The lean that balances a bend, atan(v²/(g·r)), capped short of where tyres let go and eased in.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct CorneringLean {
    /// Radians, positive leaning left.
    pub angle: f64,
}

impl CorneringLean {
    pub const GRAVITY: f64 = 9.81;
    pub const MAX_ANGLE: f64 = 35.0 * PI / 180.0;
    pub const SETTLE_S: f64 = 0.35;

    pub fn balance(speed: f64, curvature: f64) -> f64 {
        (speed * speed * curvature / Self::GRAVITY).atan().clamp(-Self::MAX_ANGLE, Self::MAX_ANGLE)
    }

    pub fn update(&mut self, speed: f64, curvature: f64, dt: f64) {
        let target = Self::balance(speed, curvature);
        self.angle += (target - self.angle) * (1.0 - (-dt / Self::SETTLE_S).exp());
    }
}

/// Out of the saddle in bouts on climbs, and to sprint when power jumps well over the recent effort.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct SaddlePosture {
    pub standing: f64,
    pub sprint: f64,
    clock: f64,
    recent_power: Option<f64>,
    sprinting: bool,
}

impl SaddlePosture {
    pub const FIRST_GRADE: f64 = 0.05;
    pub const STEEP_GRADE: f64 = 0.12;
    pub const RISE_S: f64 = 0.7;
    pub const SPRINT_RISE_S: f64 = 0.35;
    pub const SURGE_RATIO: f64 = 1.5;
    pub const SPRINT_FTP: f64 = 1.5;
    pub const HOLD_RATIO: f64 = 1.2;
    pub const HOLD_FTP: f64 = 1.2;
    pub const RECENT_S: f64 = 30.0;
    pub const SPRINT_CADENCE: f64 = 50.0;

    /// `seed` offsets the bouts, so a group doesn't stand up together.
    pub fn new(seed: f64) -> Self {
        Self { clock: seed, ..Default::default() }
    }

    pub fn steepness(grade: f64) -> f64 {
        ((grade - Self::FIRST_GRADE) / (Self::STEEP_GRADE - Self::FIRST_GRADE)).clamp(0.0, 1.0)
    }

    /// Bouts of 6 to 20 s, one every 40 s on a gentle climb down to every 22 s on a steep one.
    pub fn wants_to_stand(grade: f64, cadence: f64, clock: f64) -> bool {
        let steep = Self::steepness(grade);
        if !(steep > 0.0 && cadence > 30.0) {
            return false;
        }
        let (period, bout) = (40.0 - 18.0 * steep, 6.0 + 14.0 * steep);
        clock % period < bout
    }

    pub fn sprints(power: f64, recent: f64, ftp: f64, cadence: f64, already: bool) -> bool {
        if !(cadence > Self::SPRINT_CADENCE && ftp > 0.0) {
            return false;
        }
        if already {
            return power >= Self::HOLD_RATIO * recent && power >= Self::HOLD_FTP * ftp;
        }
        power >= Self::SURGE_RATIO * recent && power >= Self::SPRINT_FTP * ftp
    }

    pub fn update(&mut self, grade: f64, cadence: f64, power: Option<f64>, ftp: Option<f64>, dt: f64) {
        self.clock += dt;
        if let (Some(power), Some(ftp)) = (power, ftp) {
            let recent = self.recent_power.unwrap_or(power);
            self.sprinting = Self::sprints(power, recent, ftp, cadence, self.sprinting);
            self.recent_power = Some(recent + (power - recent) * (1.0 - (-dt / Self::RECENT_S).exp()));
        } else {
            self.sprinting = false;
        }
        let climbing = Self::wants_to_stand(grade, cadence, self.clock);
        let target = if self.sprinting || climbing { 1.0 } else { 0.0 };
        let step = dt / if self.sprinting { Self::SPRINT_RISE_S } else { Self::RISE_S };
        self.standing = if target > self.standing { target.min(self.standing + step) } else { target.max(self.standing - step) };
        let sprint_target = if self.sprinting { 1.0 } else { 0.0 };
        self.sprint =
            if sprint_target > self.sprint { sprint_target.min(self.sprint + step) } else { sprint_target.max(self.sprint - dt / Self::RISE_S) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_rider_stands_on_a_steep_climb_and_sits_on_the_flat() {
        let mut p = SaddlePosture::new(0.0);
        for _ in 0..40 {
            p.update(0.10, 80.0, None, None, 0.05);
        }
        assert_eq!(p.standing, 1.0);
        for _ in 0..40 {
            p.update(0.0, 80.0, None, None, 0.05);
        }
        assert_eq!(p.standing, 0.0);
    }

    #[test]
    fn a_surge_over_one_and_a_half_ftp_is_a_sprint() {
        let mut p = SaddlePosture::new(0.0);
        for _ in 0..200 {
            p.update(0.0, 90.0, Some(200.0), Some(250.0), 0.05);
        }
        for _ in 0..20 {
            p.update(0.0, 110.0, Some(800.0), Some(250.0), 0.05);
        }
        assert_eq!((p.standing, p.sprint), (1.0, 1.0));
    }

    #[test]
    fn the_lean_balances_the_bend_within_the_grip() {
        assert!((CorneringLean::balance(10.0, 1.0 / 20.0) - (100.0f64 / (9.81 * 20.0)).atan()).abs() < 1e-12);
        assert_eq!(CorneringLean::balance(20.0, 0.5), CorneringLean::MAX_ANGLE);
        let mut lean = CorneringLean::default();
        lean.update(10.0, 0.05, 0.35);
        assert!(lean.angle > 0.0 && lean.angle < CorneringLean::balance(10.0, 0.05));
    }
}
