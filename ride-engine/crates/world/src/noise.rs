//! Deterministic noise for the world: the same seed gives the same island on every device and every run.

/// Smooth value noise in -1...1 on a unit grid.
pub fn value(x: f64, y: f64, seed: u64) -> f64 {
    let xi = x.floor() as i64;
    let yi = y.floor() as i64;
    let fx = x - x.floor();
    let fy = y - y.floor();
    let sx = fx * fx * (3.0 - 2.0 * fx);
    let sy = fy * fy * (3.0 - 2.0 * fy);
    let top = hash(xi, yi, seed) + (hash(xi + 1, yi, seed) - hash(xi, yi, seed)) * sx;
    let bottom = hash(xi, yi + 1, seed) + (hash(xi + 1, yi + 1, seed) - hash(xi, yi + 1, seed)) * sx;
    top + (bottom - top) * sy
}

/// Fractal noise: octaves of value noise, each twice as fine and half as strong. Roughly -1...1.
pub fn fbm(x: f64, y: f64, octaves: u32, seed: u64) -> f64 {
    let (mut sum, mut amplitude, mut frequency) = (0.0, 0.5, 1.0);
    for octave in 0..octaves {
        sum += value(x * frequency, y * frequency, seed.wrapping_add(octave as u64)) * amplitude;
        amplitude *= 0.5;
        frequency *= 2.03;
    }
    sum / (1.0 - 0.5f64.powi(octaves as i32))
}

/// Ridged noise: sharp crests where value noise crosses zero, for mountain ridges. 0...1.
pub fn ridged(x: f64, y: f64, octaves: u32, seed: u64) -> f64 {
    let (mut sum, mut amplitude, mut frequency, mut weight) = (0.0, 0.5, 1.0, 1.0);
    for octave in 0..octaves {
        let mut n = 1.0 - value(x * frequency, y * frequency, seed.wrapping_add(97).wrapping_add(octave as u64)).abs();
        n *= n * weight;
        weight = crate::swift::smin(1.0, n * 2.0);
        sum += n * amplitude;
        amplitude *= 0.5;
        frequency *= 2.1;
    }
    sum
}

pub fn hash(i: i64, j: i64, seed: u64) -> f64 {
    let mut h = (i as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15);
    h ^= (j as u64).wrapping_mul(0xC2B2_AE3D_27D4_EB4F);
    h ^= seed.wrapping_mul(0x1656_67B1_9E37_79F9);
    h = (h ^ (h >> 31)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    h = (h ^ (h >> 29)).wrapping_mul(0x94D0_49BB_1331_11EB);
    (h >> 11) as f64 / (1u64 << 53) as f64 * 2.0 - 1.0
}
