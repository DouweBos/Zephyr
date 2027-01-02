//! Marl quarry cuttings: each marl cave's face stands at the foot of the hill it was cut into, a level quarry floor
//! before it and the ground behind raised to the face's top, its flanks easing back into the land.

use crate::landmarks::{self, LandmarkKind};
use crate::swift::{smax, smoothstep};
use crate::world_map::WorldMap;

/// The cave model's face: its half width and height over the floor (`buildings_heuvelland_ruins.py`'s `marl_cave`).
pub const FACE_HALF_M: f64 = 7.0;
pub const FACE_TOP_M: f64 = 7.0;
/// How much higher the hill stands behind the face than its top.
pub const HILL_ABOVE_M: f64 = 4.5;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Cutting {
    pub x: f64,
    pub y: f64,
    /// The way the cave's mouth faces, toward its road.
    pub facing: (f64, f64),
    pub floor: f64,
}

/// The caves' cuttings, from the landmarks as placed.
pub fn of(map: &WorldMap) -> Vec<Cutting> {
    landmarks::place(map)
        .iter()
        .filter(|m| m.kind == LandmarkKind::MarlCave)
        .map(|m| {
            let angle = cave_heading(m.heading);
            Cutting { x: m.x, y: m.y, facing: (angle.cos(), angle.sin()), floor: map.height(m.x, m.y) }
        })
        .collect()
}

/// A cave's mouth (the model's +x) turned from its landmark's heading, which runs along the road, to face the road.
pub fn cave_heading(heading: f64) -> f64 {
    heading + std::f64::consts::FRAC_PI_2
}

impl Cutting {
    /// The ground at a point with this cutting in it, from the land's height there.
    pub fn height(&self, x: f64, y: f64, raw: f64) -> f64 {
        let (dx, dy) = (x - self.x, y - self.y);
        // Metres behind the model's origin (its face is 0.35 m ahead of it) and out to either side.
        let back = -(dx * self.facing.0 + dy * self.facing.1);
        let out = (dx * self.facing.1 - dy * self.facing.0).abs();
        if back < -20.0 || back > 46.0 || out > 26.0 {
            return raw;
        }
        // A notch cut into the hill: a level floor before the face, between flanks that come forward past its ends.
        let past = (out - (FACE_HALF_M - 0.5)).max(0.0);
        let level = smoothstep(-16.0, -7.0, back) * smoothstep(FACE_HALF_M + 3.0, FACE_HALF_M, out) * smoothstep(3.0, 0.5, back);
        let floor = raw + (self.floor - raw) * level;
        let (from, run) = (0.5 - 1.6 * past.min(5.0), 3.0 + 1.0 * past);
        let rise = smoothstep(from, from + run, back) * smoothstep(42.0, 12.0, back) * smoothstep(24.0, FACE_HALF_M - 0.5, out);
        // The hill goes on rising behind the face's top, so it reads as cut into the slope, not a wall on the flat.
        let crown = HILL_ABOVE_M * smoothstep(4.0, 16.0, back) * smoothstep(44.0, 18.0, back) * smoothstep(24.0, FACE_HALF_M, out);
        smax(floor, self.floor + FACE_TOP_M * rise + crown)
    }
}
