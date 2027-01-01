//! The climates as the terrain shader paints them (spec/composites/aeolia-climates.md), on the land cover's grid:
//! five planes of palette for the GPU and a sixth naming the two climates that hold each texel, for the trees' species
//! and the air round the camera. None when the island is all temperate, so today's look isn't touched.

use world::climate::{Climate, ClimateField, NO_SNOW};

/// Planes of four bytes a texel: grass and the climates' share; dry grass and aridity; soil and the snowline; rock;
/// sand; then the two climates holding the texel and the first's share of them.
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
        (0..width).map(|i| texel(climates, &field.weights(min_x + i as f64 * step, min_y + j as f64 * step))).collect()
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

impl ClimatePicture {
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
