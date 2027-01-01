//! The climates round the camera (spec/composites/aeolia-climates.md): which climates hold a point, read from the
//! land cover's climate planes, and the air and grade they give, eased so the light never jumps. Temperate leaves the
//! forecast exactly as it came.

use glam::Vec3;

/// The planes the GPU samples; the sixth, which climates hold each texel, stays on the CPU.
pub const GPU_PLANES: usize = 5;
const IDS: usize = 5;
/// Neutral air: fog, clouds, drizzle, rain, sun, haze, shimmer, gust, and the haze's falloff per metre up (a fog
/// bank's, lying low).
pub const NEUTRAL_AIR: [f32; 9] = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0, 0.0];
/// Neutral grade: warmth, saturation, contrast.
pub const NEUTRAL_GRADE: [f32; 3] = [0.0, 1.0, 1.0];
/// Seconds the air takes to come most of the way (63%) to a new climate's.
pub const EASE_S: f32 = 3.0;
/// A camera jump longer than this takes the new place's air at once: a new route or a portal.
pub const JUMP_M: f32 = 400.0;

/// Each climate's share at x, z (the renderer's axes: z is south), by the texels round it; empty with no climates.
pub fn weights(l: &zwl::LandCover, x: f32, z: f32) -> Vec<(usize, f32)> {
    let Some(c) = &l.climate else { return vec![] };
    let (w, h) = (l.width as usize, l.height as usize);
    let size = w * h * 4;
    if c.layers.len() < size * (IDS + 1) {
        return vec![];
    }
    let ids = &c.layers[size * IDS..size * (IDS + 1)];
    let fx = ((x - l.min[0]) / l.step).clamp(0.0, (w - 1) as f32);
    let fy = ((-z - l.min[1]) / l.step).clamp(0.0, (h - 1) as f32);
    let (i0, j0) = (fx.floor() as usize, fy.floor() as usize);
    let (tx, ty) = (fx - i0 as f32, fy - j0 as f32);
    let mut out: Vec<(usize, f32)> = Vec::with_capacity(3);
    let mut add = |id: usize, v: f32| {
        if v <= 0.0 {
            return;
        }
        match out.iter_mut().find(|e| e.0 == id) {
            Some(e) => e.1 += v,
            None => out.push((id, v)),
        }
    };
    for (di, dj, k) in [(0, 0, (1.0 - tx) * (1.0 - ty)), (1, 0, tx * (1.0 - ty)), (0, 1, (1.0 - tx) * ty), (1, 1, tx * ty)] {
        let (i, j) = ((i0 + di).min(w - 1), (j0 + dj).min(h - 1));
        let t = &ids[(j * w + i) * 4..(j * w + i) * 4 + 4];
        let first = t[2] as f32 / 255.0;
        add(t[0] as usize, k * first);
        add(t[1] as usize, k * (1.0 - first));
    }
    out.sort_by(|a, b| b.1.total_cmp(&a.1));
    out
}

/// The climates' air and grade in these shares, for a camera `height` metres up; temperate (index 0) and unknown
/// climates count as neutral. A fog bank with a top thins out round it and is gone above, and holds its haze low.
pub fn blend(climates: &[zwl::ClimateInfo], weights: &[(usize, f32)], height: f32) -> ([f32; 9], [f32; 3]) {
    let (mut air, mut grade) = ([0.0f32; 9], [0.0f32; 3]);
    let mut total = 0.0;
    for &(i, w) in weights {
        let (a, g) = match climates.get(i) {
            Some(c) if i != 0 => {
                let mut a = [0.0; 9];
                a[..8].copy_from_slice(&c.air[..8]);
                let top = c.air[8];
                if top > 0.0 {
                    a[0] *= 1.0 - smoothstep(top - 150.0, top + 150.0, height);
                    a[8] = 1.0 / top;
                }
                (a, c.grade)
            }
            _ => (NEUTRAL_AIR, NEUTRAL_GRADE),
        };
        (0..9).for_each(|k| air[k] += a[k] * w);
        (0..3).for_each(|k| grade[k] += g[k] * w);
        total += w;
    }
    let rest = (1.0 - total).max(0.0);
    (0..9).for_each(|k| air[k] += NEUTRAL_AIR[k] * rest);
    (0..3).for_each(|k| grade[k] += NEUTRAL_GRADE[k] * rest);
    (air, grade)
}

fn smoothstep(a: f32, b: f32, x: f32) -> f32 {
    let t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// The air round the camera as the frames go by.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Air {
    pub air: [f32; 9],
    pub grade: [f32; 3],
    eye: Option<Vec3>,
}

impl Default for Air {
    fn default() -> Self {
        Air { air: NEUTRAL_AIR, grade: NEUTRAL_GRADE, eye: None }
    }
}

impl Air {
    /// Eases toward the climates at `eye` over `dt` seconds; the first frame and a jump take them at once.
    pub fn update(&mut self, land: Option<&zwl::LandCover>, eye: Vec3, dt: f32) {
        let target = match land.and_then(|l| l.climate.as_ref().map(|c| (l, c))) {
            Some((l, c)) => blend(&c.climates, &weights(l, eye.x, eye.z), eye.y),
            None => (NEUTRAL_AIR, NEUTRAL_GRADE),
        };
        let jumped = self.eye.is_none_or(|e| e.distance(eye) > JUMP_M);
        self.eye = Some(eye);
        let k = if jumped { 1.0 } else { 1.0 - (-dt / EASE_S).exp() };
        let near = |a: f32, b: f32| (a - b).abs() < 1e-4;
        for i in 0..9 {
            self.air[i] += (target.0[i] - self.air[i]) * k;
            if near(self.air[i], target.0[i]) {
                self.air[i] = target.0[i];
            }
        }
        for i in 0..3 {
            self.grade[i] += (target.1[i] - self.grade[i]) * k;
            if near(self.grade[i], target.1[i]) {
                self.grade[i] = target.1[i];
            }
        }
    }

    /// Shifts the forecast by the climates: more or less cloud and fog, rain held off or drizzle under cloud, the
    /// sun's strength and the wind's gusts. Neutral air leaves it exactly as it came.
    pub fn apply(&self, a: &mut zwl::Atmosphere) {
        if self.air == NEUTRAL_AIR {
            return;
        }
        let [fog, clouds, drizzle, rain, sun, _, _, gust, _] = self.air;
        a.clouds = (a.clouds + clouds).clamp(0.0, 1.0);
        a.fog = (a.fog + fog * (0.4 + 0.6 * a.clouds)).clamp(0.0, 1.0);
        a.rain = (a.rain * rain + drizzle * smoothstep(0.45, 0.85, a.clouds) * 0.35).clamp(0.0, 1.0);
        a.wetness = a.wetness.max(a.rain * 0.8).clamp(0.0, 1.0);
        a.key_strength *= sun;
        a.wind_speed *= gust;
    }

    /// The haze's density times this.
    pub fn haze(&self) -> f32 {
        self.air[5]
    }

    /// The haze's falloff per metre up: a fog bank's, thick on the water and the valleys and thin on the hills.
    pub fn falloff(&self) -> f32 {
        self.air[8]
    }

    /// Heat shimmer now: the climates' over clear, dry daylight.
    pub fn shimmer(&self, a: &zwl::Atmosphere) -> f32 {
        self.air[6] * a.daylight.clamp(0.0, 1.0) * (1.0 - a.clouds.clamp(0.0, 1.0)) * (1.0 - a.rain.clamp(0.0, 1.0))
    }
}

#[cfg(test)]
#[path = "climate_tests.rs"]
mod tests;
