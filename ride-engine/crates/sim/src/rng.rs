//! SplitMix64 (ZephyrKit's `SeededRandom`) and the draws Swift's standard library makes from it, bit for bit, so a
//! seed gives the same group, roster and surfaces here as in Swift.

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct SeededRandom {
    state: u64,
}

impl SeededRandom {
    pub fn new(seed: u64) -> Self {
        Self { state: seed }
    }

    pub fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    /// Swift's `next(upperBound:)`: Lemire's multiply-shift with rejection.
    pub fn next_below(&mut self, upper: u64) -> u64 {
        assert!(upper != 0);
        let mut m = (self.next_u64() as u128) * (upper as u128);
        if (m as u64) < upper {
            let t = upper.wrapping_neg() % upper;
            while (m as u64) < t {
                m = (self.next_u64() as u128) * (upper as u128);
            }
        }
        (m >> 64) as u64
    }

    /// `Double.random(in: lo...hi, using:)`.
    pub fn double_closed(&mut self, lo: f64, hi: f64) -> f64 {
        let delta = hi - lo;
        let max = 1u64 << 53;
        let r = self.next_below(max + 1);
        if r == max {
            return hi;
        }
        delta * (r as f64 * (f64::EPSILON / 2.0)) + lo
    }

    /// `Double.random(in: lo..<hi, using:)`.
    pub fn double_half_open(&mut self, lo: f64, hi: f64) -> f64 {
        loop {
            let delta = hi - lo;
            // Swift masks the low 53 bits here rather than drawing below a bound.
            let r = self.next_u64() & ((1u64 << 53) - 1);
            let v = delta * (r as f64 * (f64::EPSILON / 2.0)) + lo;
            if v != hi {
                return v;
            }
        }
    }

    /// `Int.random(in: lo...hi, using:)`.
    pub fn int_closed(&mut self, lo: i64, hi: i64) -> i64 {
        let delta = hi.wrapping_sub(lo) as u64;
        if delta == u64::MAX {
            return self.next_u64() as i64;
        }
        (lo as u64).wrapping_add(self.next_below(delta + 1)) as i64
    }

    /// `Int.random(in: lo..<hi, using:)`.
    pub fn int_half_open(&mut self, lo: i64, hi: i64) -> i64 {
        let delta = hi.wrapping_sub(lo) as u64;
        (lo as u64).wrapping_add(self.next_below(delta)) as i64
    }

    /// `Bool.random(using:)`.
    pub fn bool(&mut self) -> bool {
        (self.next_u64() >> 17) & 1 == 0
    }

    /// `shuffle(using:)`: Swift's forward Fisher–Yates.
    pub fn shuffle<T>(&mut self, items: &mut [T]) {
        if items.len() < 2 {
            return;
        }
        let mut amount = items.len();
        let mut current = 0;
        while amount > 1 {
            let r = self.int_half_open(0, amount as i64) as usize;
            amount -= 1;
            items.swap(current, current + r);
            current += 1;
        }
    }

    /// `randomElement(using:)`.
    pub fn pick<'a, T>(&mut self, items: &'a [T]) -> Option<&'a T> {
        if items.is_empty() {
            return None;
        }
        Some(&items[self.int_half_open(0, items.len() as i64) as usize])
    }
}

/// Swift's `remainder(_:_:)`: IEEE remainder, exact, so any correct implementation agrees.
pub fn remainder(x: f64, y: f64) -> f64 {
    libm::remainder(x, y)
}

/// Swift's `Double.rounded()`: half away from zero, which Rust's `round` also does.
pub fn rounded(x: f64) -> f64 {
    x.round()
}
