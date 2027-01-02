//! Your best's ghost posed beside you through a segment: on the road where its trace has it, a metre to your left (or
//! right when you're at the left edge), pedalling at its own speed. It's no rider of the group: the renderer draws it
//! on its own, see-through and casting no shadow.

use glam::Vec3;
use sim::ride::RideSession;

use super::avatar::Avatar;
use super::host::segment_boards::GhostSpot;
use super::lanes::{drawn_across, LINE_CLEAR_M};
use super::pose::{rider, Motion};
use super::posture::{curvature, CorneringLean, SaddlePosture};

/// How far beside you the ghost rides.
pub const SIDE_M: f64 = 1.0;
/// The cadence it's drawn pedalling at while it moves.
const CADENCE: f64 = 88.0;

#[derive(Debug, Clone)]
pub struct GhostPoser {
    motion: Motion,
    /// Its distance at the last frame, for its speed.
    last: Option<f64>,
    speed: f64,
}

impl GhostPoser {
    pub fn new(frame_scale: f32) -> Self {
        let motion = Motion {
            avatar: Avatar::new(frame_scale, 0.4),
            posture: SaddlePosture::new(3.1),
            lean: CorneringLean::default(),
            glide: Default::default(),
            lane: Default::default(),
            across: Default::default(),
        };
        Self { motion, last: None, speed: 0.0 }
    }

    /// The ghost at `spot` `dt` after the last frame, or None when there's none to draw.
    pub fn frame(&mut self, s: &RideSession, spot: Option<GhostSpot>, frame_scale: f32, dt: f32) -> Option<zwl::FrameRider> {
        let Some(spot) = spot else {
            self.last = None;
            self.speed = 0.0;
            return None;
        };
        let route = &s.route;
        let d = spot.distance;
        if let Some(last) = self.last.filter(|_| dt > 0.0) {
            let now = ((d - last) / dt as f64).max(0.0);
            self.speed += (now - self.speed) * (dt as f64 * 6.0).min(1.0);
        }
        self.last = Some(d);
        self.motion.avatar.frame_scale = frame_scale;
        let you = s.group.you();
        let (mine, _) = drawn_across(route, s.distance, you.lane);
        let clear = (route.paved_half_width(d) - LINE_CLEAR_M).max(0.0);
        let across = if mine - SIDE_M >= -clear { mine - SIDE_M } else { (mine + SIDE_M).min(clear) };
        let cadence = if self.speed > 0.5 { CADENCE } else { 0.0 };
        let m = &mut self.motion;
        // Crossing to your other side when the road runs out, it eases over as a rider does.
        let (across, across_speed, _) = m.across.step(0, 0, route, d, across, self.speed, dt as f64);
        m.lean.update(self.speed, curvature(route, d, 6.0), dt as f64);
        m.avatar.pedal(cadence, self.speed, dt);
        m.posture.update(route.smoothed_grade(d, 30.0), cadence, None, Some(s.ftp), dt as f64);
        Some(rider(route.rider_pose_across(d, across, across_speed, self.speed), m, Vec3::ZERO))
    }
}
