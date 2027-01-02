//! The climates as the terrain shader paints them (spec/composites/aeolia-climates.md), on the land cover's grid:
//! five planes of palette for the GPU and a sixth naming the two climates that hold each texel, for the trees' species
//! and the air round the camera. None when the island is all temperate, so today's look isn't touched.

use world::climate::{Climate, ClimateField, NO_SNOW};

/// Planes of four bytes a texel: grass and the climates' share; dry grass and aridity; soil and the snowline; rock and
/// outcrops (how much of the texel is bare rock); sand; then the two climates holding the texel and the first's share.
pub const PLANES: usize = 6;
/// The planes the GPU samples.
pub const GPU_PLANES: usize = 5;
/// A snowline byte counts this many metres: 255 is none.
pub const SNOW_STEP: f64 = NO_SNOW / 255.0;

#[derive(Clone, Debug, PartialEq)]
pub struct ClimatePicture {
    pub width: usize,
    pub height: usize,
    /// `PLANES` planes, each row by row from the south-west, four bytes a texel.
    pub layers: Vec<u8>,
    /// The profiles the texels number, temperate first.
    pub climates: Vec<Climate>,
}

fn byte(v: f64) -> u8 {
    (v.clamp(0.0, 1.0) * 255.0).round() as u8
}

/// One texel's planes from the climates' shares there.
pub fn texel(climates: &[Climate], weights: &[(usize, f64)]) -> [[u8; 4]; PLANES] {
    let mut out = [[0u8; 4]; PLANES];
    let own: Vec<(&Climate, f64)> = weights.iter().filter(|(i, _)| *i != 0).map(|&(i, w)| (&climates[i], w)).collect();
    let share: f64 = own.iter().map(|e| e.1).sum();
    if share > 0.0 {
        let mix = |f: &dyn Fn(&Climate) -> f64| own.iter().map(|(c, w)| f(c) * w).sum::<f64>() / share;
        let colour = |plane: &mut [u8; 4], f: &dyn Fn(&Climate) -> [f32; 3]| {
            for k in 0..3 {
                plane[k] = byte(mix(&|c| f(c)[k] as f64));
            }
        };
        colour(&mut out[0], &|c| c.grass.0);
        out[0][3] = byte(share);
        colour(&mut out[1], &|c| c.dry.0);
        out[1][3] = byte(mix(&|c| c.aridity));
        colour(&mut out[2], &|c| c.soil.0);
        out[2][3] = (mix(&|c| c.snow()) / SNOW_STEP).round().clamp(0.0, 255.0) as u8;
        colour(&mut out[3], &|c| c.rock.0);
        out[3][3] = byte(mix(&|c| c.outcrops) * share);
        colour(&mut out[4], &|c| c.sand.0);
    }
    let first = weights.first().copied().unwrap_or((0, 1.0));
    let second = weights.get(1).copied().unwrap_or((first.0, 0.0));
    let pair = (first.1 + second.1).max(1e-9);
    out[5] = [first.0 as u8, second.0 as u8, byte(first.1 / pair), 255];
    out
}

/// The climates over the grid `min` plus `step` times `width` by `height`, or None when the island is all temperate.
pub fn paint(field: &ClimateField, min_x: f64, min_y: f64, step: f64, width: usize, height: usize) -> Option<ClimatePicture> {
    if field.is_temperate() {
        return None;
    }
    let climates = &field.climates.list;
    let row = |j: usize| -> Vec<[[u8; 4]; PLANES]> {
        (0..width)
            .map(|i| {
                let (x, y) = (min_x + i as f64 * step, min_y + j as f64 * step);
                let mut t = texel(climates, &field.weights(x, y));
                t[3][3] = byte(outcrop(x, y, t[3][3] as f64 / 255.0));
                t
            })
            .collect()
    };
    #[cfg(not(target_arch = "wasm32"))]
    let rows: Vec<Vec<[[u8; 4]; PLANES]>> = {
        use rayon::prelude::*;
        (0..height).into_par_iter().map(row).collect()
    };
    #[cfg(target_arch = "wasm32")]
    let rows: Vec<Vec<[[u8; 4]; PLANES]>> = (0..height).map(row).collect();
    let size = width * height * 4;
    let mut layers = vec![0u8; size * PLANES];
    for (j, r) in rows.iter().enumerate() {
        for (i, t) in r.iter().enumerate() {
            for (p, px) in t.iter().enumerate() {
                let at = p * size + (j * width + i) * 4;
                layers[at..at + 4].copy_from_slice(px);
            }
        }
    }
    Some(ClimatePicture { width, height, layers, climates: climates.clone() })
}

/// How much of the ground at x, y is bare rock for a climate's `outcrops` share: patches a hundred metres to half a
/// kilometre across, more of them and larger the higher the share, none at 0. Baked here so the trees stand clear of
/// the same patches the terrain shader paints.
pub fn outcrop(x: f64, y: f64, share: f64) -> f64 {
    if share <= 0.0 {
        return 0.0;
    }
    let n = 0.65 * value_noise(x / 420.0, y / 420.0, 11) + 0.35 * value_noise(x / 150.0, y / 150.0, 23);
    let edge = 1.0 - share;
    let t = ((n - edge + 0.08) / 0.16).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// Smooth value noise in 0..1 on a unit lattice.
fn value_noise(x: f64, y: f64, salt: u32) -> f64 {
    let hash = |i: i64, j: i64| -> f64 {
        let mut h = (i as u32).wrapping_mul(73_856_093) ^ (j as u32).wrapping_mul(19_349_663) ^ salt.wrapping_mul(83_492_791);
        h ^= h >> 13;
        h = h.wrapping_mul(1_274_126_177);
        h ^= h >> 16;
        (h & 0xffff) as f64 / 65535.0
    };
    let (i, j) = (x.floor() as i64, y.floor() as i64);
    let (fx, fy) = (x - x.floor(), y - y.floor());
    let (sx, sy) = (fx * fx * (3.0 - 2.0 * fx), fy * fy * (3.0 - 2.0 * fy));
    let a = hash(i, j) + (hash(i + 1, j) - hash(i, j)) * sx;
    let b = hash(i, j + 1) + (hash(i + 1, j + 1) - hash(i, j + 1)) * sx;
    a + (b - a) * sy
}

impl ClimatePicture {
    /// The climates' `stand` at texel i, j (the two holding it, by the first's share).
    pub fn stand(&self, i: usize, j: usize) -> f64 {
        let t = &self.plane(5)[(j * self.width + i) * 4..][..4];
        let of = |k: u8| self.climates.get(k as usize).map_or(0.0, |c| c.stand);
        let share = t[2] as f64 / 255.0;
        of(t[0]) * share + of(t[1]) * (1.0 - share)
    }

    pub fn plane(&self, p: usize) -> &[u8] {
        let size = self.width * self.height * 4;
        &self.layers[p * size..(p + 1) * size]
    }

    pub fn to_file(&self) -> level::ClimateFile {
        level::ClimateFile {
            width: self.width,
            height: self.height,
            layers: self.layers.clone(),
            climates: serde_json::to_string(&self.climates).expect("climates serialise"),
        }
    }

    pub fn from_file(f: &level::ClimateFile) -> Result<Self, String> {
        if f.planes() != PLANES {
            return Err(format!("climate.bin has {} planes, not {PLANES}", f.planes()));
        }
        let climates: Vec<Climate> = serde_json::from_str(&f.climates).map_err(|e| e.to_string())?;
        Ok(ClimatePicture { width: f.width, height: f.height, layers: f.layers.clone(), climates })
    }
}
