//! The ground cover's randomness: a seeded PCG32 as Godot's RandomNumberGenerator is, fractal simplex noise standing
//! in for FastNoiseLite's, and the shaders' sine hash and value noise.

use glam::Vec2;

/// PCG32, seeded per chunk so placement is the same every ride.
pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Self {
        let mut r = Rng(0);
        r.next();
        r.0 = r.0.wrapping_add(seed);
        r.next();
        r
    }

    /// A seed from a few integers, as Godot's `hash([..])` gives one.
    pub fn seed(parts: &[i64]) -> u64 {
        parts.iter().fold(0x9e37_79b9_7f4a_7c15u64, |h, &p| {
            let mut z = h ^ (p as u64).wrapping_add(0x9e37_79b9_7f4a_7c15).wrapping_add(h << 6).wrapping_add(h >> 2);
            z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
            z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
            z ^ (z >> 31)
        })
    }

    pub fn next(&mut self) -> u32 {
        let old = self.0;
        self.0 = old.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
        let shifted = (((old >> 18) ^ old) >> 27) as u32;
        shifted.rotate_right((old >> 59) as u32)
    }

    /// 0 to 1.
    pub fn f(&mut self) -> f32 {
        (self.next() >> 8) as f32 / (1u32 << 24) as f32
    }

    pub fn range(&mut self, a: f32, b: f32) -> f32 {
        a + (b - a) * self.f()
    }

    /// 0 to n - 1.
    pub fn below(&mut self, n: usize) -> usize {
        self.next() as usize % n.max(1)
    }

    /// The `i`th candidate's own stream off this one, which it leaves where it is: a candidate the ground rejects
    /// then draws no numbers from its neighbours', so a chunk rebuilt on finer ground keeps every other placement.
    pub fn fork(&self, i: u32) -> Rng {
        Rng::new(Rng::seed(&[self.0 as i64, i as i64]))
    }
}

/// FastNoiseLite's fractal (FBm) noise: octaves of 2D simplex at doubling frequency and halving weight, scaled back
/// into -1 to 1.
pub struct Fractal {
    seed: f32,
    frequency: f32,
    octaves: u32,
}

impl Fractal {
    pub const fn new(seed: u32, frequency: f32, octaves: u32) -> Self {
        Self { seed: seed as f32, frequency, octaves }
    }

    pub fn get(&self, x: f32, z: f32) -> f32 {
        let (mut sum, mut amp, mut bound, mut f) = (0.0, 1.0, 0.0, self.frequency);
        for o in 0..self.octaves {
            let s = self.seed + o as f32;
            sum += simplex(x * f + s * 31.7, z * f - s * 17.3) * amp;
            bound += amp;
            amp *= 0.5;
            f *= 2.0;
        }
        sum / bound
    }
}

fn grad(i: i32, j: i32, x: f32, y: f32) -> f32 {
    let mut h = (i.wrapping_mul(501_125_321) ^ j.wrapping_mul(1_136_930_381)) as u32;
    h = h.wrapping_mul(0x2766_35b5);
    h ^= h >> 15;
    let a = (h & 0xffff) as f32 / 65536.0 * std::f32::consts::TAU;
    a.cos() * x + a.sin() * y
}

/// 2D smooth simplex noise (OpenSimplex2S's kernel, as Godot's FastNoiseLite defaults to): every skewed lattice point
/// within reach adds (2/3 - d²)⁴ along its gradient, about -1 to 1.
pub fn simplex(x: f32, y: f32) -> f32 {
    const F2: f32 = 0.366_025_4;
    const G2: f32 = 0.211_324_87;
    let s = (x + y) * F2;
    let (i, j) = ((x + s).floor() as i32, (y + s).floor() as i32);
    let mut n = 0.0;
    for dj in -1..=2 {
        for di in -1..=2 {
            let (pi, pj) = (i + di, j + dj);
            let t = (pi + pj) as f32 * G2;
            let (dx, dy) = (x - (pi as f32 - t), y - (pj as f32 - t));
            let a = 2.0 / 3.0 - dx * dx - dy * dy;
            if a > 0.0 {
                n += a * a * a * a * grad(pi, pj, dx, dy);
            }
        }
    }
    (n * 18.24).clamp(-1.0, 1.0)
}

/// The shaders' hash: fract(sin(dot(p, (127.1, 311.7))) * 43758.5453).
pub fn hash(p: Vec2) -> f32 {
    let h = ((p.x as f64 * 127.1 + p.y as f64 * 311.7).sin() * 43758.5453) as f64;
    (h - h.floor()) as f32
}

/// The shaders' value noise, 0 to 1.
pub fn value_noise(p: Vec2) -> f32 {
    let i = p.floor();
    let f = p - i;
    let u = f * f * (Vec2::splat(3.0) - 2.0 * f);
    let (a, b) = (hash(i), hash(i + Vec2::X));
    let (c, d) = (hash(i + Vec2::Y), hash(i + Vec2::ONE));
    let lerp = |a: f32, b: f32, t: f32| a + (b - a) * t;
    lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y)
}

pub fn smoothstep(e0: f32, e1: f32, x: f32) -> f32 {
    let t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

pub fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

pub fn remap(v: f32, a: f32, b: f32, c: f32, d: f32) -> f32 {
    c + (v - a) / (b - a) * (d - c)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Godot's FastNoiseLite with the cover's settings spreads with these deviations (measured headless): the
    /// thresholds the placement reads only keep their shares if this noise spreads alike.
    #[test]
    fn fractal_spreads_as_godots() {
        for (f, o, godot) in [(0.035, 3, 0.270), (0.18, 5, 0.249), (0.004, 3, 0.273), (0.014, 2, 0.315)] {
            let n = Fractal::new(31, f, o);
            let v: Vec<f32> = (0..200_000).map(|i| n.get((i % 1000) as f32 * 1.37, (i / 1000) as f32 * 2.11)).collect();
            let mean = v.iter().sum::<f32>() / v.len() as f32;
            let sd = (v.iter().map(|x| (x - mean).powi(2)).sum::<f32>() / v.len() as f32).sqrt();
            assert!((sd - godot).abs() < 0.03, "frequency {f}: sd {sd}, Godot's {godot}");
        }
    }
}
