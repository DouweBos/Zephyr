//! Swift's numeric behaviour where the port must match it bit for bit: IEEE remainder, the standard library's
//! random(in:) algorithms over a generator, and Double's description.

/// IEEE 754 remainder, as Foundation's `remainder(_:_:)`: x minus the nearest multiple of y, ties to even.
pub fn remainder(x: f64, y: f64) -> f64 {
    let n = (x / y).round_ties_even();
    let r = x - n * y;
    // x / y can round onto a multiple it isn't nearest to.
    if (2.0 * r).abs() > y.abs() {
        let n2 = if (r > 0.0) == (y > 0.0) { n + 1.0 } else { n - 1.0 };
        x - n2 * y
    } else {
        r
    }
}

pub fn smoothstep(edge0: f64, edge1: f64, x: f64) -> f64 {
    let t = smin(1.0, smax(0.0, (x - edge0) / (edge1 - edge0)));
    t * t * (3.0 - 2.0 * t)
}

/// Swift's `min(a, b)`: `b < a ? b : a`, so NaN handling matches.
pub fn smin(a: f64, b: f64) -> f64 {
    if b < a { b } else { a }
}

/// Swift's `max(a, b)`: `b >= a ? b : a`.
pub fn smax(a: f64, b: f64) -> f64 {
    if b >= a { b } else { a }
}

/// SplitMix64, ZephyrKit's `SeededRandom`, with Swift's ways of drawing from it.
#[derive(Clone, Debug)]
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

    /// Lemire's nearly divisionless method, as `RandomNumberGenerator.next(upperBound:)`.
    pub fn next_below(&mut self, upper: u64) -> u64 {
        let mut m = (self.next_u64() as u128) * (upper as u128);
        if (m as u64) < upper {
            let t = 0u64.wrapping_sub(upper) % upper;
            while (m as u64) < t {
                m = (self.next_u64() as u128) * (upper as u128);
            }
        }
        (m >> 64) as u64
    }

    /// `Double.random(in: a..<b)`.
    pub fn range(&mut self, a: f64, b: f64) -> f64 {
        loop {
            let rand = self.next_u64() & ((1u64 << 53) - 1);
            let r = (b - a) * (rand as f64 * (f64::EPSILON / 2.0)) + a;
            if r != b {
                return r;
            }
        }
    }

    /// `Double.random(in: a...b)`.
    pub fn closed(&mut self, a: f64, b: f64) -> f64 {
        let max = 1u64 << 53;
        let rand = self.next_below(max + 1);
        if rand == max {
            return b;
        }
        (b - a) * (rand as f64 * (f64::EPSILON / 2.0)) + a
    }

    /// `Int.random(in: a..<b)`.
    pub fn int(&mut self, a: i64, b: i64) -> i64 {
        let delta = b.wrapping_sub(a) as u64;
        (a as u64).wrapping_add(self.next_below(delta)) as i64
    }

    /// `Int.random(in: a...b)`.
    pub fn int_closed(&mut self, a: i64, b: i64) -> i64 {
        let delta = b.wrapping_sub(a) as u64;
        if delta == u64::MAX {
            return self.next_u64() as i64;
        }
        (a as u64).wrapping_add(self.next_below(delta + 1)) as i64
    }

    /// `Bool.random()`.
    pub fn bool(&mut self) -> bool {
        (self.next_u64() >> 17) & 1 == 0
    }

    /// `randomElement()` of a non-empty slice.
    pub fn element<T: Copy>(&mut self, items: &[T]) -> T {
        items[self.int(0, items.len() as i64) as usize]
    }
}

/// `"\(double)"` as Swift prints it: shortest digits, `.0` on whole numbers, exponents far from 1.
pub fn describe(v: f64) -> String {
    if v.is_nan() {
        return "nan".into();
    }
    if v.is_infinite() {
        return if v > 0.0 { "inf".into() } else { "-inf".into() };
    }
    let a = v.abs();
    if a != 0.0 && (a < 1e-4 || a >= 2f64.powi(53)) {
        let s = format!("{v:e}");
        let (mantissa, exp) = s.split_once('e').unwrap();
        let e: i32 = exp.parse().unwrap();
        let sign = if e < 0 { '-' } else { '+' };
        return format!("{mantissa}e{sign}{:02}", e.abs());
    }
    let s = format!("{v}");
    if s.contains('.') { s } else { format!("{s}.0") }
}

/// Swift's `Int(x)` for a Double: truncation (Rust saturates where Swift would trap).
pub fn int(v: f64) -> i64 {
    v as i64
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn describes_as_swift_does() {
        assert_eq!(describe(-14.0), "-14.0");
        assert_eq!(describe(0.1), "0.1");
        assert_eq!(describe(1e-5), "1e-05");
        assert_eq!(describe(0.0001), "0.0001");
    }

    #[test]
    fn remainder_is_ieee() {
        assert_eq!(remainder(3.0, 2.0), -1.0);
        assert_eq!(remainder(5.0, 2.0), 1.0);
        assert_eq!(remainder(-3.0, 2.0), 1.0);
    }
}
