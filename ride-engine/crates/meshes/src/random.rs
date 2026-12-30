//! Swift's `Float.random(in:using:)` over ZephyrKit's SeededRandom (world's Double and Int draws cover the rest).

pub use world::swift::SeededRandom;

pub trait FloatRandom {
    /// `Float.random(in: a..<b, using:)`: 24 random bits of the generator's low word.
    fn float(&mut self, a: f32, b: f32) -> f32;
    /// `Float.random(in: a...b, using:)`: Lemire's method on 32-bit words.
    fn float_closed(&mut self, a: f32, b: f32) -> f32;
    /// `UInt32.random`-style bounded draw on the generator's low word.
    fn below_u32(&mut self, upper: u32) -> u32;
}

impl FloatRandom for SeededRandom {
    fn float(&mut self, a: f32, b: f32) -> f32 {
        loop {
            let rand = (self.next_u64() as u32) & ((1 << 24) - 1);
            let r = (b - a) * (rand as f32 * (f32::EPSILON / 2.0)) + a;
            if r != b {
                return r;
            }
        }
    }

    fn float_closed(&mut self, a: f32, b: f32) -> f32 {
        let max = 1u32 << 24;
        let rand = self.below_u32(max + 1);
        if rand == max {
            return b;
        }
        (b - a) * (rand as f32 * (f32::EPSILON / 2.0)) + a
    }

    fn below_u32(&mut self, upper: u32) -> u32 {
        let mut m = (self.next_u64() as u32 as u64) * upper as u64;
        if (m as u32) < upper {
            let t = 0u32.wrapping_sub(upper) % upper;
            while (m as u32) < t {
                m = (self.next_u64() as u32 as u64) * upper as u64;
            }
        }
        (m >> 32) as u32
    }
}
