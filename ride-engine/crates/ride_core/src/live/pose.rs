//! You and the drawn riders (an event's bunch, or the world's riders on their own routes) posed on the road and the ride's camera framing you (or the rider watched), as the app's
//! `WorldScene` and `Pack` placed them: written as the WorldLink frame the renderer draws.

use glam::{Mat4, Vec3};
use sim::ride::{DrawnRider, RideSession};
use sim::route::{Route, RiderPose, RoutePosition};
use sim::trainer::RoadFeel;

use super::avatar::{self, look_at, transform, Avatar};
use super::gate_view;
use super::glide::Glide;
use super::lanes;
use super::camera::{right_of, CameraMode, CameraRig, Ground, Shot, Subject, UP};
use super::posture::{curvature, CorneringLean, SaddlePosture};

#[derive(Debug, Clone, Copy)]
pub struct Motion {
    pub avatar: Avatar,
    pub posture: SaddlePosture,
    pub lean: CorneringLean,
    /// Where they're drawn along the road and across it (their lane), between the sim's ticks.
    pub glide: Glide,
    pub lane: Glide,
    /// Their place across the road as drawn, eased onto where their lane puts them.
    pub across: lanes::Across,
}

/// The app's WorldScene field of view, which the high and side cameras keep.
pub const FIELD_OF_VIEW: f32 = 56.0;
/// Riders not on the road are sunk well under the ground, as the app did for Zephyr World, which draws every rider.
const HIDDEN: Vec3 = Vec3::new(0.0, -2000.0, 0.0);

/// The camera and every rider's motion from frame to frame.
#[derive(Debug, Clone)]
pub struct Poser {
    pub rig: CameraRig,
    pub you: Motion,
    pub pack: Vec<Motion>,
    shake_clock: f32,
    /// The last shot and its subject's frame, for the gallery's stills.
    pub shot: Option<Shot>,
    pub subject: Option<StillSubject>,
    watched: Option<i64>,
    /// The sim's clock at the last frame, to tell when it has ticked.
    clock: Option<f64>,
    /// The subject's distance at the last frame, to cut the camera as they pass through a gate.
    last_distance: Option<f64>,
    /// Where the far side of a gate the subject nears comes out (map x, y), so its island streams in before they get there.
    pub beyond: Option<(f64, f64)>,
    /// You as the last frame drew you, for the apps' map to draw the same frame.
    pub shown: Option<Shown>,
}

/// You as a frame drew you: how far along, where (map x, y) and which way, and how many of the route's gates you're
/// past the middle of (wrapped onto the lap), the island the camera shows.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Shown {
    pub distance: f64,
    pub x: f64,
    pub y: f64,
    pub heading: f64,
    pub side: usize,
}

impl Shown {
    pub fn numbers(&self) -> [f64; 5] {
        [self.distance, self.x, self.y, self.heading, self.side as f64]
    }
}

/// How far before a gate its far island starts streaming in.
pub const GATE_PREFETCH_M: f64 = 600.0;
/// How far past a gate its far side stays wanted, metres.
const GATE_KEEP_M: f64 = 40.0;

/// Where the subject of the last frame stood, for a still taken from it.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct StillSubject {
    pub position: Vec3,
    pub forward: Vec3,
    pub right: Vec3,
}

impl Poser {
    /// `frame_scales` are the riders' frame sizes, you first.
    pub fn new(frame_scales: &[f32]) -> Self {
        let scale = |k: usize| frame_scales.get(k).copied().unwrap_or(1.0);
        let you = Motion { avatar: Avatar::new(scale(0), 0.0), posture: SaddlePosture::new(0.0), lean: CorneringLean::default(), glide: Glide::default(), lane: Glide::default(), across: lanes::Across::default() };
        let pack = (0..frame_scales.len().saturating_sub(1))
            .map(|k| Motion {
                avatar: Avatar::new(scale(k + 1), k as f32 * 0.9),
                posture: SaddlePosture::new(k as f64 * 7.3),
                lean: CorneringLean::default(),
                glide: Glide::default(),
                lane: Glide::default(),
                across: lanes::Across::default(),
            })
            .collect();
        Self { rig: CameraRig::new(), you, pack, shake_clock: 0.0, shot: None, subject: None, watched: None, clock: None, last_distance: None, beyond: None, shown: None }
    }

    /// A new frame size for a rider (a pace partner re-dressed), keeping their stroke.
    pub fn rescale(&mut self, frame_scales: &[f32]) {
        if let Some(s) = frame_scales.first() {
            self.you.avatar.frame_scale = *s;
        }
        for (k, m) in self.pack.iter_mut().enumerate() {
            if let Some(s) = frame_scales.get(k + 1) {
                m.avatar.frame_scale = *s;
            }
        }
    }

    pub fn set_camera(&mut self, mode: CameraMode) {
        self.rig.set_mode(mode);
    }

    /// Poses everyone `dt` after the last frame, each drawn between their distances at the sim's last two ticks,
    /// `since_tick` into the next, so the world glides; the camera on you or on the bot `watching`. `clock` is the
    /// sim's (its ticks' seconds): the ride must be advanced by each frame's time for `since_tick` to glide.
    pub fn frame(&mut self, s: &RideSession, clock: f64, since_tick: f64, watching: Option<i64>, dt: f32, ground: Ground) -> zwl::Frame {
        let route = &s.route;
        let paused = s.is_paused;
        let step = 1.0 / sim::ride::TICK_RATE;
        let ticked = self.clock != Some(clock);
        self.clock = Some(clock);
        let into = since_tick / step;
        let you_rider = s.group.you();
        let distance = self.you.glide.step(you_rider.id, s.distance, into, ticked, s.speed > 0.0 && !paused);
        let you_lane = self.you.lane.step(you_rider.id, you_rider.lane, into, ticked, false);
        let speed = s.speed;
        let power = if paused { None } else { s.metrics.power };
        let cadence = if paused { 0.0 } else { s.metrics.cadence.unwrap_or(0.0) };
        let here = route.position(distance);
        let lap = route.wrap(distance);
        let side = route.portals_m.iter().filter(|&&g| g + world::route::SPACING / 2.0 <= lap).count();
        self.shown = Some(Shown { distance, x: here.x, y: here.y, heading: here.heading, side });
        let (forward, right) = (forward_of(here.heading), right_of(here.heading));
        let target = lanes::drawn_across(route, distance, you_lane).0;
        let (you_across, you_across_speed, _) = self.you.across.step(you_rider.id, you_rider.id, route, distance, target, speed, dt as f64);
        let you_pose = route.rider_pose_across(distance, you_across, you_across_speed, speed);
        let (position, _) = placement(you_pose);
        let lane = across(position, &here);
        // Rough roads buzz the bike and the camera a few millimetres, harder the rougher and the faster.
        self.shake_clock += dt;
        let shake = shake(route.surface(distance), speed, self.shake_clock, distance);
        let ftp = Some(s.ftp);
        let you = &mut self.you;
        you.lean.update(speed, curvature(route, distance, 6.0), dt as f64);
        you.avatar.pedal(cadence, speed, dt);
        you.posture.update(route.smoothed_grade(distance, 30.0), cadence, power, ftp, dt as f64);
        let mut riders = vec![rider(you_pose, you, shake)];
        // Where each drawn rider is along which route, to carry those in a gate's near half with a carried camera.
        let mut along: Vec<Option<(&Route, f64)>> = vec![Some((route, distance))];
        let drawn = s.drawn();
        let mut followed = None;
        for (k, motion) in self.pack.iter_mut().enumerate() {
            let Some(bot) = drawn.get(k).copied().flatten() else {
                motion.glide = Glide::default();
                motion.lane = Glide::default();
                motion.across = lanes::Across::default();
                let hidden = transform(Mat4::from_translation(HIDDEN));
                riders.push(zwl::FrameRider { pieces: vec![hidden; avatar::PIECES], standing: 0.0, sprint: 0.0 });
                along.push(None);
                continue;
            };
            // On their own route a world rider is drawn on it; the key changes with the route, and `across` carries them over.
            let road = bot.route;
            let d = motion.glide.step(bot.key, bot.distance, into, ticked, bot.speed > 0.0);
            let lane = motion.lane.step(bot.key, bot.lane, into, ticked, false);
            motion.lean.update(bot.speed, curvature(road, d, 6.0), dt as f64);
            motion.avatar.pedal(bot.cadence, bot.speed, dt);
            motion.posture.update(road.smoothed_grade(d, 30.0), bot.cadence, Some(bot.power), Some(bot.ftp), dt as f64);
            let target = lanes::drawn_across(road, d, lane).0;
            let (across_m, across_speed, ahead) = motion.across.step(bot.id, bot.key, road, d, target, bot.speed, dt as f64);
            let d = d + ahead;
            let pose = road.rider_pose_across(d, across_m, across_speed, bot.speed);
            riders.push(rider(pose, motion, Vec3::ZERO));
            along.push(Some((road, d)));
            if Some(bot.id) == watching {
                followed = Some((bot, d, pose, *motion));
            }
        }
        if watching != self.watched {
            self.watched = watching;
            self.rig.cut();
        }
        let you = &self.you;
        let subject = match followed {
            Some((bot, d, pose, m)) => bot_subject(bot, d, pose, &m),
            None => Subject {
                route,
                distance,
                position,
                forward,
                right,
                lane,
                crank: you.avatar.crank,
                cadence,
                standing: you.posture.standing as f32,
                sprint: you.posture.sprint as f32,
                lean: you.lean.angle as f32,
                frame_scale: you.avatar.frame_scale,
            },
        };
        self.subject = Some(StillSubject { position: subject.position, forward: subject.forward, right: subject.right });
        self.through_gates(subject.route, subject.distance);
        let mut shot = self.rig.shot(&subject, dt, FIELD_OF_VIEW, ground);
        if let Some(carry) = gate_view::carried(subject.route, subject.distance, shot.from) {
            (shot.from, shot.look, shot.up) = (carry.transform_point3(shot.from), carry.transform_point3(shot.look), carry.transform_vector3(shot.up));
            let gate = gate_view::near_half(subject.route, subject.distance);
            for (r, a) in riders.iter_mut().zip(&along) {
                if a.is_some_and(|(road, d)| std::ptr::eq(road, subject.route) && gate_view::near_half(road, d) == gate) {
                    r.pieces.iter_mut().for_each(|p| *p = gate_view::moved(carry, p));
                }
            }
        }
        self.shot = Some(shot);
        // The rider's eye rides the bike's buzz; the others shake a little more, as a camera on a car would.
        let buzz = if self.rig.mode == CameraMode::FirstPerson { 1.0 } else { 1.4 };
        let camera = avatar::looking(shot.from + shake * buzz, shot.look + shake * 0.6, shot.up);
        zwl::Frame { camera: transform(camera), field_of_view: shot.field_of_view, riders, view: self.rig.mode as u8 }
    }

    /// Cuts the camera as the subject passes a gate's middle, and points the stream at the far side of the next gate.
    pub(super) fn through_gates(&mut self, route: &Route, distance: f64) {
        if route.portals_m.is_empty() {
            (self.last_distance, self.beyond) = (None, None);
            return;
        }
        let half = world::route::SPACING / 2.0;
        if let Some(last) = self.last_distance {
            let (lo, hi) = if distance >= last { (last, distance) } else { (distance, last) };
            let crossed = route.gate_between(lo - half, hi - half).filter(|&g| g + half > lo && g + half <= hi);
            match crossed {
                // Riding on through, the camera already carried up to the veil goes on; backwards, it starts over.
                Some(g) if distance >= last && (hi - lo) < 500.0 => self.rig.turn(gate_view::turn(route, g)),
                _ if crossed.is_some() || (hi - lo) > 500.0 => self.rig.cut(),
                _ => {}
            }
        }
        self.last_distance = Some(distance);
        // Kept a little past the gate too: a frame drawn from the camera before the cut still keeps the far side.
        self.beyond = route.gate_between(distance - world::route::SPACING - GATE_KEEP_M, distance + GATE_PREFETCH_M).map(|g| {
            let p = route.position(g + world::route::SPACING);
            (p.x, p.y)
        });
    }

    /// The rider standing still at `distance` with the camera at `camera` (camera-to-world): the Garage's stage.
    pub fn still_frame(&mut self, route: &Route, distance: f64, camera: Mat4, field_of_view: f32) -> zwl::Frame {
        self.you.avatar.crank = 1.1;
        let pose = route.rider_pose(distance, 0.0, 0.0, 0.0);
        let mut riders = vec![rider(pose, &self.you, Vec3::ZERO)];
        let hidden = transform(Mat4::from_translation(HIDDEN));
        riders.extend(self.pack.iter().map(|_| zwl::FrameRider { pieces: vec![hidden; avatar::PIECES], standing: 0.0, sprint: 0.0 }));
        zwl::Frame { camera: transform(camera), field_of_view, riders, view: CameraMode::Chase as u8 }
    }
}

fn forward_of(heading: f64) -> Vec3 {
    Vec3::new(heading.cos() as f32, 0.0, -heading.sin() as f32)
}

/// The rider `bot` as the camera follows them (`WorldScene.watchedSubject`).
fn bot_subject<'a>(bot: DrawnRider<'a>, d: f64, pose: RiderPose, m: &Motion) -> Subject<'a> {
    let route = bot.route;
    let here = route.position(d);
    let position = placement(pose).0;
    Subject {
        route,
        distance: d,
        position,
        forward: forward_of(here.heading),
        right: right_of(here.heading),
        lane: across(position, &here),
        crank: m.avatar.crank,
        cadence: bot.cadence,
        standing: m.posture.standing as f32,
        sprint: m.posture.sprint as f32,
        lean: m.lean.angle as f32,
        frame_scale: m.avatar.frame_scale,
    }
}

pub fn placement(pose: RiderPose) -> (Vec3, Vec3) {
    let position = Vec3::new(pose.x as f32, pose.elevation_m as f32 + 0.08, -pose.y as f32);
    (position, position + Vec3::new(pose.heading.cos() as f32, 0.0, -pose.heading.sin() as f32) * 2.5)
}

/// How far right of the road's middle `position` is, for the cameras that frame the rider from the road.
fn across(position: Vec3, here: &RoutePosition) -> f32 {
    ((position.x as f64 - here.x) * here.heading.sin() + (-position.z as f64 - here.y) * -here.heading.cos()) as f32
}

/// A rider posed on the road's drawn curve and tarmac, leaned and pedalling.
pub(crate) fn rider(pose: RiderPose, motion: &Motion, shake: Vec3) -> zwl::FrameRider {
    let (position, target) = placement(pose);
    let root = look_at(position + shake, target + shake * 0.5) * Mat4::from_rotation_z(motion.lean.angle as f32);
    let pieces = motion.avatar.pieces(root).into_iter().map(transform).collect();
    zwl::FrameRider { pieces, standing: motion.posture.standing as f32, sprint: motion.posture.sprint as f32 }
}

/// A vertical jitter: up to 6 mm on cobbles at 30 km/h, scaled like its road feel, from sines that never line up.
/// Gravel buzzes at its bumps' spacing passing under the wheel at `travelled` metres, forest dirt knocking at roots.
fn shake(surface: sim::surface::RoadSurface, speed: f64, time: f32, travelled: f64) -> Vec3 {
    let strength = RoadFeel::on(surface, speed, 1.0).intensity as f32 / 55.0;
    if strength <= 0.0 {
        return Vec3::ZERO;
    }
    let tau = 2.0 * std::f32::consts::PI;
    let Some(spacing) = bump_spacing(surface) else {
        let buzz = (time * tau * 17.0).sin() * 0.5 + (time * tau * 23.7 + 1.3).sin() * 0.3 + (time * tau * 31.1 + 2.1).sin() * 0.2;
        return UP * (buzz * 0.006 * strength);
    };
    let p = (travelled / spacing).rem_euclid(1000.0) as f32 * tau;
    let mut buzz = p.sin() * 0.55 + (p * 1.63 + 1.3).sin() * 0.3 + (p * 2.71 + 2.1).sin() * 0.15;
    if surface == sim::surface::RoadSurface::Forest {
        buzz = buzz * 0.6 + root_knock(travelled) * 1.6;
    }
    UP * (buzz * 0.006 * strength)
}

/// Metres between a gravel grade's bumps (spec/engine/ride-simulation.md, Buzz pitch).
fn bump_spacing(surface: sim::surface::RoadSurface) -> Option<f64> {
    use sim::surface::RoadSurface::*;
    Some(match surface {
        Hardpack => 0.30,
        Gravel => 0.35,
        Forest => 0.45,
        Chunky => 0.7,
        Sand => 1.4,
        _ => return None,
    })
}

/// A root crossing forest dirt every 3–7 m: a sharp knock dying away over half a metre.
fn root_knock(travelled: f64) -> f32 {
    let k = (travelled / 5.0).floor();
    // Each 5 m cell has its root 1.5–3.5 m in, so roots fall 3–7 m apart.
    let at = k * 5.0 + 1.5 + ((k * 91.7).sin() * 4375.5).fract().abs() * 2.0;
    let d = (travelled - at) as f32;
    if !(0.0..0.5).contains(&d) {
        return 0.0;
    }
    (-d * 10.0).exp() * (d * 60.0).sin()
}

#[cfg(test)]
mod tests {
    use super::shake;
    use sim::surface::RoadSurface;

    #[test]
    fn rough_roads_shake_the_camera_and_bike() {
        let times: Vec<f32> = (0..60).map(|k| k as f32 / 60.0).collect();
        let peak = |s: RoadSurface, speed: f64| times.iter().map(|&t| shake(s, speed, t, t as f64 * speed).y.abs()).fold(0.0f32, f32::max);
        assert_eq!(peak(RoadSurface::Asphalt, 10.0), 0.0);
        let cobbles = peak(RoadSurface::Cobbles, 10.0);
        assert!(cobbles > 0.003 && cobbles <= 0.0061, "{cobbles}");
        assert!(peak(RoadSurface::Gravel, 10.0) < cobbles);
        assert_eq!(peak(RoadSurface::Cobbles, 0.0), 0.0);
    }

    #[test]
    fn each_gravel_grade_buzzes_at_its_own_strength_and_pitch() {
        let speed = 8.0;
        // A second at 8 m/s sampled finely: the peak, and how often the buzz crosses zero (its pitch).
        let trace = |s: RoadSurface| -> Vec<f32> { (0..4800).map(|k| k as f32 / 4800.0).map(|t| shake(s, speed, t, t as f64 * speed).y).collect() };
        let peak = |s: RoadSurface| trace(s).iter().fold(0.0f32, |m, y| m.max(y.abs()));
        let crossings = |s: RoadSurface| trace(s).windows(2).filter(|w| (w[0] > 0.0) != (w[1] > 0.0)).count();
        let grades = [RoadSurface::Hardpack, RoadSurface::Gravel, RoadSurface::Chunky, RoadSurface::Sand];
        for g in grades {
            assert!(peak(g) > 0.0, "{g:?} doesn't buzz");
            if g != RoadSurface::Chunky {
                assert!(peak(RoadSurface::Chunky) > peak(g), "chunky isn't the strongest: {g:?}");
                assert!(crossings(RoadSurface::Chunky) < crossings(g) || g == RoadSurface::Sand, "chunky isn't slower than {g:?}");
            }
        }
        assert!(crossings(RoadSurface::Hardpack) > crossings(RoadSurface::Chunky) * 2);
        assert!(crossings(RoadSurface::Sand) < crossings(RoadSurface::Chunky));
        // Forest dirt knocks at its roots: over 30 m its peak beats fine gravel's of the same road feel.
        let over = |s: RoadSurface| (0..6000).map(|k| k as f64 * 0.005).map(|d| shake(s, speed, d as f32 / 8.0, d).y.abs()).fold(0.0f32, f32::max);
        assert!(over(RoadSurface::Forest) > over(RoadSurface::Gravel) * 1.2, "{} {}", over(RoadSurface::Forest), over(RoadSurface::Gravel));
    }
}
