//! The ride's numbers for a HUD, flat so the C interface hands them over as they are.

use super::trainer::Role;
use super::LiveRide;

/// NaN where there's no reading (no heart rate strap, no ERG target).
#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct RideState {
    pub power_w: f64,
    pub cadence_rpm: f64,
    pub heart_rate_bpm: f64,
    pub speed_kph: f64,
    /// Ridden since the start, and where on the route (wrapped onto a lap).
    pub distance_m: f64,
    pub route_m: f64,
    pub route_length_m: f64,
    /// The grade the trainer feels: the road's over the next 50 m.
    pub grade: f64,
    pub elevation_m: f64,
    pub climbed_m: f64,
    pub elapsed_s: f64,
    /// The share of air drag the riders ahead take off you.
    pub draft: f64,
    pub erg_target_w: f64,
    pub lap: u32,
    /// Bits by `Role`: which devices are connected; bit 4 set once the trainer has granted control.
    pub devices: u32,
    pub riders: u32,
    pub manual: u32,
}

impl RideState {
    pub fn of(ride: &LiveRide) -> Self {
        let s = &ride.session;
        let m = &s.metrics;
        let nan = f64::NAN;
        let mut devices = (0..4).filter(|&k| ride.trainer.names[k].is_some()).fold(0u32, |bits, k| bits | 1 << k);
        if ride.trainer.has_control() {
            devices |= 1 << 4;
        }
        let route_m = s.route.wrap(s.distance);
        Self {
            power_w: s.display_power.map(|p| p as f64).or(m.power).unwrap_or(0.0),
            cadence_rpm: m.cadence.unwrap_or(0.0),
            heart_rate_bpm: m.heart_rate.unwrap_or(nan),
            speed_kph: s.speed * 3.6,
            distance_m: s.ridden(),
            route_m,
            route_length_m: s.route.length_m(),
            grade: s.route.grade(s.distance),
            elevation_m: s.route.elevation(s.distance),
            climbed_m: s.climbed,
            elapsed_s: ride.elapsed,
            lap: s.lap().max(1) as u32,
            draft: s.draft,
            erg_target_w: s.player.as_ref().and_then(|p| p.target_watts()).map(|w| w as f64).unwrap_or(nan),
            devices,
            riders: s.group.drawn().iter().filter(|b| b.is_on_road).count() as u32 + 1,
            manual: ride.manual.is_some() as u32,
        }
    }

    pub fn connected(&self, role: Role) -> bool {
        self.devices & (1 << role as u32) != 0
    }
}
