//! What the ground cover's layers share: their noises and the test of whether anything may grow at a point
//! (ground_cover.gd's `_ground`, `_bank_rise`, `_framing`).

use glam::{Vec2, Vec3};

use super::cards::in_ditch;
use super::noise::{Fractal, Rng};
use super::terrain::{Ground, Sample};

/// The ground under a point where cover may grow: height, normal, packed uv, metres to the road and polder share
/// (negative on a climb island, packing its rock, snow and alpine shares).
#[derive(Clone, Copy, Debug)]
pub struct Spot {
    pub height: f32,
    pub normal: Vec3,
    pub uv: Vec2,
    pub roadside: f32,
    pub polder: f32,
}

/// The roadside the bake gives a town's built-up ground (7 m), with slack for the grid's interpolation.
pub const BUILT_UP: f32 = 7.15;

/// Every road's verge ends at 7.3 m, so less off its mesh is a town's built-up ground, mown as a lawn: only the
/// cards' short lawn grows there.
pub fn built_up(g: &Ground, x: f32, z: f32, roadside: f32) -> bool {
    roadside < BUILT_UP && !g.on_road(x, z, 0.0, false)
}

pub struct Cover {
    pub patches: Fractal,
    pub detail: Fractal,
    /// Where a climb island's far woods thin out between its forest map's (Aeolia's come from the bake).
    pub woods: Fractal,
    /// Where the roadside runs of hedge and tree line are, tens of metres long with gaps between.
    pub runs: Fractal,
}

impl Default for Cover {
    fn default() -> Self {
        Self {
            patches: Fractal::new(31, 0.035, 3),
            detail: Fractal::new(47, 0.18, 5),
            woods: Fractal::new(83, 0.004, 3),
            runs: Fractal::new(59, 0.014, 2),
        }
    }
}

impl Cover {
    /// The ground under a point, if ground cover may grow there. With `edge`, right up to the road, for the caller to
    /// keep off its tarmac.
    pub fn spot(&self, g: &Ground, x: f32, z: f32, rng: &mut Rng, edge: bool, sampled: Option<Sample>) -> Option<Spot> {
        let s = sampled.or_else(|| g.sample(x, z))?;
        let (uv, normal) = (s.uv, s.normal);
        let roadside = uv.x % 100.0;
        // Beaches lie below 3 m, but polders are fields down to their ditches. A roadside bank is grassed up its face.
        let steepest = if roadside < 26.0 && uv.y >= 0.0 { 0.66 } else { 0.8 };
        let low = if uv.y > 0.5 { 1.0 } else { 3.0 };
        if (!edge && roadside < 7.35 + rng.f() * 0.5) || normal.y < steepest || s.height < low {
            return None;
        }
        if edge && built_up(g, x, z, roadside) {
            return None;
        }
        // A sea cliff's face is bare rock, only its brink turfed.
        if normal.y < 0.93 && uv.y >= 0.0 && g.sea_cliff_at(x, z) > 0.4 {
            return None;
        }
        // A climb island's rock grows next to nothing, its snow nothing.
        if uv.y < 0.0 {
            let zones = (-uv.y - 1.0 + 0.001).floor();
            if rng.f() < zones.rem_euclid(100.0) / 99.0 * 0.96 + (zones / 100.0).floor() / 99.0 {
                return None;
            }
        }
        Some(Spot { height: s.height, normal, uv, roadside, polder: uv.y })
    }

    pub fn roadside(&self, g: &Ground, x: f32, z: f32) -> f32 {
        g.sample(x, z).map_or(99.0, |s| s.uv.x % 100.0)
    }

    /// The direction away from the road at a point, from its roadside distance's slope; None at a junction.
    pub fn away(&self, g: &Ground, x: f32, z: f32) -> Option<Vec2> {
        let r = |x, z| self.roadside(g, x, z);
        let grad = Vec2::new(r(x + 1.5, z) - r(x - 1.5, z), r(x, z + 1.5) - r(x, z - 1.5)) / 3.0;
        (grad.length() >= 0.6).then(|| grad.normalize())
    }

    /// The direction away from the road, its roadside distance's slope over 6 m so the grid's 2 m cells don't
    /// turn it; None at a junction or fork.
    pub fn along_road(&self, g: &Ground, x: f32, z: f32) -> Option<Vec2> {
        let r = |x, z| self.roadside(g, x, z);
        let grad = Vec2::new(r(x + 3.0, z) - r(x - 3.0, z), r(x, z + 3.0) - r(x, z - 3.0)) / 6.0;
        (grad.length() >= 0.6).then(|| grad.normalize())
    }

    /// How far the ground at a roadside point stands above the road's level shoulder (9 m out) across from it.
    pub fn bank_rise(&self, g: &Ground, x: f32, z: f32, s: &Spot) -> f32 {
        let Some(n) = self.away(g, x, z) else { return 0.0 };
        let q = Vec2::new(x, z) - n * (s.roadside - 9.0);
        g.sample(q.x, q.y).map_or(0.0, |shoulder| s.height - shoulder.height)
    }

    /// How thick the roadside framing grows (0 none, 1 a full hedge), by region: hedgerows on the Downs and in the
    /// hills, gorse on the heath, thin runs in the polder, none on dunes, marsh, vines or the climb islands.
    pub fn framing(&self, g: &Ground, x: f32, z: f32, s: &Spot) -> f32 {
        if s.polder < 0.0 {
            return 0.0;
        }
        let region = g.region_at(x, z);
        if region[0] > 0.4 || region[1] > 0.4 || region[3] > 0.4 || g.lakeshore_at(x, z) > 0.3 {
            return 0.0;
        }
        if s.polder > 0.5 {
            return if in_ditch(x, z) { 0.0 } else { 0.35 };
        }
        if region[2] > 0.4 { 0.7 } else { 1.0 }
    }
}
