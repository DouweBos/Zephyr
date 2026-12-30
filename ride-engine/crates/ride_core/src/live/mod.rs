//! A live ride: `sim`'s RideSession driven each frame from a power source (the trainer and sensors, or a manual power
//! for testing), you and the bunch posed on the route and the ride's camera, written as the WorldLink frame the app's
//! WorldScene sends Zephyr World today (app `Ride/WorldScene.swift`, `Ride/World/Pack.swift`).

pub mod avatar;
pub mod camera;
pub mod posture;
mod roadside;
mod state;
pub mod trainer;
#[cfg(test)]
mod tests;
#[cfg(test)]
mod trainer_tests;

use sim::route::RiderPose;
use avatar::{look_at, transform, Avatar};
use camera::{right_of, CameraMode, CameraRig, Ground, Shot, Subject};
use glam::{Mat4, Vec3};
use posture::{curvature, CorneringLean, SaddlePosture};
use sim::ride::{Metrics, RideSession, RideSetup, TICK_RATE};
use sim::route::Route;
use sim::trainer::{RoadFeel, TrainerFeel};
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

#[derive(Debug, Clone, Copy)]
struct Motion {
    avatar: Avatar,
    posture: SaddlePosture,
    lean: CorneringLean,
}

/// The app's WorldScene field of view, which the high and side cameras keep.
const FIELD_OF_VIEW: f32 = 56.0;
/// Riders not on the road are sunk well under the ground, as the app does for Zephyr World, which draws every rider.
const HIDDEN: Vec3 = Vec3::new(0.0, -2000.0, 0.0);

pub struct LiveRide {
    pub session: RideSession,
    pub trainer: TrainerLink,
    pub rig: CameraRig,
    you: Motion,
    pack: Vec<Motion>,
    /// Watts and rpm from the keyboard or a slider, in place of the sensors; None rides on the sensors.
    pub manual: Option<(f64, f64)>,
    clock: f64,
    since_tick: f64,
    elapsed: f64,
    last_refresh: f64,
    shake_clock: f32,
    shot: Option<Shot>,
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
            partner: None,
            event: None,
            event_session_id: None,
            feel: TrainerFeel::default(),
        };
        let mut session = RideSession::new(setup);
        session.start(0.0, options.unix, false);
        let scale = |k: usize| frame_scales.get(k).copied().unwrap_or(1.0);
        let you = Motion { avatar: Avatar::new(scale(0), 0.0), posture: SaddlePosture::new(0.0), lean: CorneringLean::default() };
        let count = frame_scales.len().saturating_sub(1);
        let pack = (0..count)
            .map(|k| Motion {
                avatar: Avatar::new(scale(k + 1), k as f32 * 0.9),
                posture: SaddlePosture::new(k as f64 * 7.3),
                lean: CorneringLean::default(),
            })
            .collect();
        Self { session, trainer: TrainerLink::default(), rig: CameraRig::new(), you, pack, manual: None, clock: 0.0, since_tick: 0.0, elapsed: 0.0, last_refresh: 0.0, shake_clock: 0.0, shot: None }
    }

    pub fn clock(&self) -> f64 {
        self.clock
    }

    pub fn set_camera(&mut self, mode: CameraMode) {
        self.rig.set_mode(mode);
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

    /// Where you are this frame: the sim's distance carried on by the part of a tick since, so the world glides.
    fn shown_distance(&self) -> f64 {
        self.session.distance + self.session.speed * self.since_tick
    }

    /// Poses everyone and the camera for a frame `dt` after the last, as WorldLink's frame message carries them.
    pub fn frame(&mut self, dt: f32, ground: Ground) -> zwl::Frame {
        let route = &self.session.route;
        let distance = self.shown_distance();
        let (speed, power) = (self.session.speed, self.session.metrics.power);
        let cadence = self.session.metrics.cadence.unwrap_or(0.0);
        let (you_lane, you_lane_speed) = (self.session.group.you().lane, self.session.group.you().lane_speed);
        let here = route.position(distance);
        let (forward, right) = (Vec3::new(here.heading.cos() as f32, 0.0, -here.heading.sin() as f32), right_of(here.heading));
        let (position, _) = placement(route.rider_pose(distance, you_lane, you_lane_speed, speed));
        let lane = across(position, &here);
        // Rough roads buzz the bike and the camera a few millimetres, harder the rougher and the faster.
        self.shake_clock += dt;
        let shake = shake(route.surface(distance), speed, self.shake_clock);
        let ftp = Some(self.session.ftp);
        let you = &mut self.you;
        you.lean.update(speed, curvature(route, distance, 6.0), dt as f64);
        you.avatar.pedal(cadence, speed, dt);
        you.posture.update(route.smoothed_grade(distance, 30.0), cadence, power, ftp, dt as f64);
        let mut riders = vec![rider(route.rider_pose(distance, you_lane, you_lane_speed, speed), you, shake)];
        let bots = self.session.group.drawn();
        for (k, motion) in self.pack.iter_mut().enumerate() {
            let Some(bot) = bots.get(k).filter(|b| b.is_on_road) else {
                let hidden = transform(Mat4::from_translation(HIDDEN));
                riders.push(zwl::FrameRider { pieces: vec![hidden; avatar::PIECES], standing: 0.0, sprint: 0.0 });
                continue;
            };
            let d = bot.distance + bot.speed * self.since_tick;
            motion.lean.update(bot.speed, curvature(route, d, 6.0), dt as f64);
            motion.avatar.pedal(bot.cadence(), bot.speed, dt);
            motion.posture.update(route.smoothed_grade(d, 30.0), bot.cadence(), Some(bot.power), Some(bot.ftp), dt as f64);
            riders.push(rider(route.rider_pose(d, bot.lane, bot.lane_speed, bot.speed), motion, Vec3::ZERO));
        }
        let subject = Subject {
            route,
            distance,
            position,
            forward,
            right,
            lane,
            crank: self.you.avatar.crank,
            cadence,
            standing: self.you.posture.standing as f32,
            sprint: self.you.posture.sprint as f32,
            lean: self.you.lean.angle as f32,
            frame_scale: self.you.avatar.frame_scale,
        };
        let shot = self.rig.shot(&subject, dt, FIELD_OF_VIEW, ground);
        self.shot = Some(shot);
        // The rider's eye rides the bike's buzz; the others shake a little more, as a camera on a car would.
        let buzz = if self.rig.mode == CameraMode::FirstPerson { 1.0 } else { 1.4 };
        let camera = avatar::looking(shot.from + shake * buzz, shot.look + shake * 0.6, shot.up);
        zwl::Frame { camera: transform(camera), field_of_view: shot.field_of_view, riders, view: self.rig.mode as u8 }
    }

    /// The numbers the HUD shows.
    pub fn state(&self) -> RideState {
        RideState::of(self)
    }
}

/// A rider's place on the road (y up, z south) and a point 2.5 m ahead they face, as the app's `WorldScene.placement`.
fn placement(pose: RiderPose) -> (Vec3, Vec3) {
    let position = Vec3::new(pose.x as f32, pose.elevation_m as f32 + 0.08, -pose.y as f32);
    (position, position + Vec3::new(pose.heading.cos() as f32, 0.0, -pose.heading.sin() as f32) * 2.5)
}

/// How far right of the road's middle `position` is, for the cameras that frame the rider from the road.
fn across(position: Vec3, here: &sim::route::RoutePosition) -> f32 {
    ((position.x as f64 - here.x) * here.heading.sin() + (-position.z as f64 - here.y) * -here.heading.cos()) as f32
}

/// A rider posed on the road's drawn curve and tarmac, leaned and pedalling.
fn rider(pose: RiderPose, motion: &Motion, shake: Vec3) -> zwl::FrameRider {
    let (position, target) = placement(pose);
    let root = look_at(position + shake, target + shake * 0.5) * Mat4::from_rotation_z(motion.lean.angle as f32);
    let pieces = motion.avatar.pieces(root).into_iter().map(transform).collect();
    zwl::FrameRider { pieces, standing: motion.posture.standing as f32, sprint: motion.posture.sprint as f32 }
}

/// A vertical jitter: up to 6 mm on cobbles at 30 km/h, scaled like its road feel, from sines that never line up.
fn shake(surface: sim::surface::RoadSurface, speed: f64, time: f32) -> Vec3 {
    let strength = RoadFeel::on(surface, speed, 1.0).intensity as f32 / 55.0;
    if strength <= 0.0 {
        return Vec3::ZERO;
    }
    let tau = 2.0 * std::f32::consts::PI;
    let buzz = (time * tau * 17.0).sin() * 0.5 + (time * tau * 23.7 + 1.3).sin() * 0.3 + (time * tau * 31.1 + 2.1).sin() * 0.2;
    Vec3::new(0.0, buzz * 0.006 * strength, 0.0)
}
