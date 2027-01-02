//! A live ride: `sim`'s RideSession driven each frame from a power source (the trainer and sensors, or a manual power
//! for testing), you and the bunch posed on the route and the ride's camera, written as the WorldLink frame the app's
//! WorldScene sends Zephyr World today (app `Ride/WorldScene.swift`, `Ride/World/Pack.swift`).

pub mod avatar;
pub mod camera;
mod gate_view;
pub mod ghost;
pub mod glide;
pub mod host;
pub mod lanes;
pub mod pose;
pub mod posture;
mod roadside;
mod state;
pub mod trainer;
#[cfg(test)]
mod tests;
#[cfg(test)]
mod host_tests;
#[cfg(test)]
mod trainer_tests;
#[cfg(test)]
mod camera_tests;
#[cfg(test)]
mod posture_tests;
#[cfg(test)]
mod link_tests;
#[cfg(test)]
mod smooth_tests;
#[cfg(test)]
mod spacing_tests;
#[cfg(test)]
mod inside_tests;
#[cfg(test)]
mod judder_tests;
#[cfg(test)]
mod lane_tests;

use camera::{CameraMode, Ground};
use pose::Poser;
use sim::ride::{Metrics, RideSession, RideSetup, TICK_RATE};
use sim::route::Route;
use sim::trainer::TrainerFeel;
use sim::workout::activity::{PowerSource, PowerSourceKind, RideDevice, RideDeviceKind};
pub use state::RideState;
use trainer::{Role, TrainerLink};

/// Who rides and where they start. `day` is whole days since 2001-01-01 UTC (it seeds the bunch); `unix` the wall clock.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RideOptions {
    pub start_m: f64,
    pub ftp: f64,
    pub kg: f64,
    pub threshold_hr: f64,
    pub day: i64,
    pub unix: f64,
}

impl Default for RideOptions {
    fn default() -> Self {
        Self { start_m: 0.0, ftp: 250.0, kg: 72.0, threshold_hr: 170.0, day: 0, unix: 0.0 }
    }
}

pub struct LiveRide {
    pub session: RideSession,
    pub trainer: TrainerLink,
    pub poser: Poser,
    /// Watts and rpm from the keyboard or a slider, in place of the sensors; None rides on the sensors.
    pub manual: Option<(f64, f64)>,
    clock: f64,
    since_tick: f64,
    elapsed: f64,
    last_refresh: f64,
}

impl LiveRide {
    /// A ride on `route`; `frame_scales` are the riders' frame sizes, you first, as their Rider messages carry them.
    pub fn new(route: Route, options: RideOptions, frame_scales: &[f32]) -> Self {
        let setup = RideSetup {
            route,
            start_m: options.start_m,
            ftp: options.ftp,
            kg: options.kg,
            threshold_hr: options.threshold_hr,
            day: options.day,
            workout: None,
            pacer: None,
            second_of_day: 43_200.0,
            event: None,
            event_session_id: None,
            feel: TrainerFeel::default(),
        };
        let mut session = RideSession::new(setup);
        session.start(0.0, options.unix, false);
        Self { session, trainer: TrainerLink::default(), poser: Poser::new(frame_scales), manual: None, clock: 0.0, since_tick: 0.0, elapsed: 0.0, last_refresh: 0.0 }
    }

    pub fn clock(&self) -> f64 {
        self.clock
    }

    pub fn set_camera(&mut self, mode: CameraMode) {
        self.poser.set_camera(mode);
    }

    /// Runs the ride `dt` seconds on: the sensors' or manual power into the sim at its 20 Hz, the trainer told what to do.
    pub fn tick(&mut self, dt: f64) {
        let dt = dt.clamp(0.0, 0.25);
        let step = 1.0 / TICK_RATE;
        self.since_tick += dt;
        while self.since_tick >= step {
            self.since_tick -= step;
            self.clock += step;
            self.session.metrics = self.metrics();
            let riding = self.session.phase == sim::ride::Phase::Riding && !self.session.is_paused;
            self.session.tick(step, self.clock);
            if riding {
                self.elapsed += step;
            }
            for command in self.session.take_commands() {
                self.trainer.apply(&command, self.clock);
            }
        }
        if self.clock - self.last_refresh >= 1.0 {
            self.last_refresh = self.clock;
            self.trainer.refresh(self.clock);
        }
    }

    fn metrics(&self) -> Metrics {
        let t = &self.trainer;
        let heart_rate = t.heart_rate();
        let mut devices: Vec<RideDevice> = [(Role::Trainer, RideDeviceKind::Trainer), (Role::PowerMeter, RideDeviceKind::PowerMeter), (Role::Cadence, RideDeviceKind::Cadence), (Role::HeartRate, RideDeviceKind::HeartRate)]
            .into_iter()
            .filter_map(|(role, kind)| t.names[role as usize].clone().map(|name| RideDevice { kind, name }))
            .collect();
        if let Some((watts, rpm)) = self.manual {
            devices.retain(|d| d.kind == RideDeviceKind::HeartRate);
            let source = PowerSource { kind: PowerSourceKind::Trainer, name: "Manual".into() };
            return Metrics { power: Some(watts), cadence: Some(if watts > 0.0 { rpm } else { 0.0 }), heart_rate, source: Some(source), devices };
        }
        let power = t.power(self.clock);
        let source = power.map(|(_, kind)| {
            let role = if kind == PowerSourceKind::PowerMeter { Role::PowerMeter } else { Role::Trainer };
            PowerSource { kind, name: t.names[role as usize].clone().unwrap_or_default() }
        });
        Metrics { power: power.map(|p| p.0), cadence: t.cadence(self.clock), heart_rate, source, devices }
    }

    /// Poses everyone and the camera for a frame `dt` after the last, as WorldLink's frame message carries them.
    pub fn frame(&mut self, dt: f32, ground: Ground) -> zwl::Frame {
        self.poser.frame(&self.session, self.clock, self.since_tick, None, dt, ground)
    }

    /// The numbers the HUD shows.
    pub fn state(&self) -> RideState {
        RideState::of(self)
    }
}

