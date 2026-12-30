//! Apple's simd as Swift calls it, bit for bit: the header functions clang compiles with FP contraction (cross, matrix
//! products, quaternion matrices fuse into FMAs), `simd_normalize`'s estimate and two Newton steps, and libsystem's
//! `__invert_f3`. Swift's own SIMD arithmetic is element-wise and never fused, as the operators here are.

use std::ops::{Add, AddAssign, Div, DivAssign, Index, IndexMut, Mul, MulAssign, Neg, Sub, SubAssign};

macro_rules! vector {
    ($name:ident, $n:literal, $($f:ident),+) => {
        #[derive(Clone, Copy, Debug, Default, PartialEq)]
        pub struct $name { $(pub $f: f32),+ }

        impl $name {
            pub const ZERO: Self = Self { $($f: 0.0),+ };
            pub const fn new($($f: f32),+) -> Self { Self { $($f),+ } }
            pub const fn splat(v: f32) -> Self { Self { $($f: v),+ } }
            pub fn to_array(self) -> [f32; $n] { [$(self.$f),+] }
            pub fn map(self, f: impl Fn(f32) -> f32) -> Self { Self { $($f: f(self.$f)),+ } }
            /// `simd_abs`.
            pub fn abs(self) -> Self { self.map(f32::abs) }
            /// `simd_max`/`simd_min` element-wise, NaN as Swift's `max`.
            pub fn max(self, o: Self) -> Self { Self { $($f: smaxf(self.$f, o.$f)),+ } }
            pub fn min(self, o: Self) -> Self { Self { $($f: sminf(self.$f, o.$f)),+ } }
        }
        impl Add for $name { type Output = Self; fn add(self, o: Self) -> Self { Self { $($f: self.$f + o.$f),+ } } }
        impl Sub for $name { type Output = Self; fn sub(self, o: Self) -> Self { Self { $($f: self.$f - o.$f),+ } } }
        impl Mul for $name { type Output = Self; fn mul(self, o: Self) -> Self { Self { $($f: self.$f * o.$f),+ } } }
        impl Div for $name { type Output = Self; fn div(self, o: Self) -> Self { Self { $($f: self.$f / o.$f),+ } } }
        impl Mul<f32> for $name { type Output = Self; fn mul(self, k: f32) -> Self { Self { $($f: self.$f * k),+ } } }
        impl Mul<$name> for f32 { type Output = $name; fn mul(self, v: $name) -> $name { $name { $($f: self * v.$f),+ } } }
        impl Div<f32> for $name { type Output = Self; fn div(self, k: f32) -> Self { Self { $($f: self.$f / k),+ } } }
        impl Add<f32> for $name { type Output = Self; fn add(self, k: f32) -> Self { Self { $($f: self.$f + k),+ } } }
        impl Sub<f32> for $name { type Output = Self; fn sub(self, k: f32) -> Self { Self { $($f: self.$f - k),+ } } }
        // Swift's SIMD prefix minus is `0 - x`, so zeros come out positive.
        impl Neg for $name { type Output = Self; fn neg(self) -> Self { Self { $($f: 0.0 - self.$f),+ } } }
        impl AddAssign for $name { fn add_assign(&mut self, o: Self) { *self = *self + o; } }
        impl SubAssign for $name { fn sub_assign(&mut self, o: Self) { *self = *self - o; } }
        impl MulAssign for $name { fn mul_assign(&mut self, o: Self) { *self = *self * o; } }
        impl MulAssign<f32> for $name { fn mul_assign(&mut self, k: f32) { *self = *self * k; } }
        impl DivAssign<f32> for $name { fn div_assign(&mut self, k: f32) { *self = *self / k; } }
        impl From<[f32; $n]> for $name { fn from(a: [f32; $n]) -> Self { let [$($f),+] = a; Self { $($f),+ } } }
    };
}

vector!(V2, 2, x, y);
vector!(V3, 3, x, y, z);
vector!(V4, 4, x, y, z, w);

pub const fn v2(x: f32, y: f32) -> V2 {
    V2::new(x, y)
}
pub const fn v3(x: f32, y: f32, z: f32) -> V3 {
    V3::new(x, y, z)
}
pub const fn v4(x: f32, y: f32, z: f32, w: f32) -> V4 {
    V4::new(x, y, z, w)
}

/// Swift's `min(a, b)` and `max(a, b)` for Float.
pub fn sminf(a: f32, b: f32) -> f32 {
    if b < a { b } else { a }
}
pub fn smaxf(a: f32, b: f32) -> f32 {
    if b >= a { b } else { a }
}

impl V3 {
    pub fn extend(self, w: f32) -> V4 {
        v4(self.x, self.y, self.z, w)
    }
}

impl V4 {
    pub fn xyz(self) -> V3 {
        v3(self.x, self.y, self.z)
    }
}

impl Index<usize> for V3 {
    type Output = f32;
    fn index(&self, i: usize) -> &f32 {
        match i {
            0 => &self.x,
            1 => &self.y,
            _ => &self.z,
        }
    }
}

impl IndexMut<usize> for V3 {
    fn index_mut(&mut self, i: usize) -> &mut f32 {
        match i {
            0 => &mut self.x,
            1 => &mut self.y,
            _ => &mut self.z,
        }
    }
}

/// Swift's `Float.pi`, rounded toward zero (one ulp under Rust's `f32::consts::PI`).
pub const PI: f32 = f32::from_bits(0x4049_0FDA);

fn fma(a: f32, b: f32, c: f32) -> f32 {
    a.mul_add(b, c)
}

/// `simd_dot`: summed left to right, unfused.
pub fn dot(a: V3, b: V3) -> f32 {
    a.x * b.x + a.y * b.y + a.z * b.z
}

pub fn dot2(a: V2, b: V2) -> f32 {
    a.x * b.x + a.y * b.y
}

pub fn length_squared(a: V3) -> f32 {
    dot(a, a)
}

pub fn length(a: V3) -> f32 {
    dot(a, a).sqrt()
}

pub fn length2(a: V2) -> f32 {
    dot2(a, a).sqrt()
}

pub fn distance(a: V3, b: V3) -> f32 {
    length(a - b)
}

/// `simd_cross`, each component one FMA as clang contracts `a*b - c*d`.
pub fn cross(a: V3, b: V3) -> V3 {
    v3(fma(a.y, b.z, -(a.z * b.y)), fma(a.z, b.x, -(a.x * b.z)), fma(a.x, b.y, -(a.y * b.x)))
}

/// `simd_normalize`: the vector times `simd_precise_rsqrt` of its squared length.
pub fn normalize(a: V3) -> V3 {
    a * rsqrt(length_squared(a))
}

pub fn normalize2(a: V2) -> V2 {
    a * rsqrt(dot2(a, a))
}

pub fn normalize4(a: V4) -> V4 {
    a * rsqrt(a.x * a.x + a.y * a.y + a.z * a.z + a.w * a.w)
}

/// `simd_precise_rsqrt` on NEON: FRSQRTE's estimate refined by two FRSQRTS steps.
pub fn rsqrt(x: f32) -> f32 {
    let mut r = rsqrt_estimate(x);
    for _ in 0..2 {
        r *= rsqrt_step(r * r, x);
    }
    r
}

/// FRSQRTS: (3 - a·b) / 2 with one rounding.
fn rsqrt_step(a: f32, b: f32) -> f32 {
    if (a == 0.0 && b.is_infinite()) || (a.is_infinite() && b == 0.0) {
        return 1.5;
    }
    fma(-a, b, 3.0) * 0.5
}

/// FRSQRTE as the Arm ARM's FPRSqrtEstimate computes it (without FEAT_RPRES): 8 bits from a 9-bit table lookup.
pub fn rsqrt_estimate(x: f32) -> f32 {
    let bits = x.to_bits();
    if x.is_nan() || x < 0.0 {
        return f32::NAN;
    }
    if x == 0.0 {
        return f32::INFINITY.copysign(x);
    }
    if x.is_infinite() {
        return 0.0;
    }
    let (mut exp, mut fraction) = (((bits >> 23) & 0xFF) as i64, ((bits & 0x7F_FFFF) as u64) << 29);
    if exp == 0 {
        // Subnormal: normalise the fraction first.
        while fraction & (1 << 51) == 0 {
            fraction <<= 1;
            exp -= 1;
        }
        fraction = (fraction << 1) & ((1 << 52) - 1);
    }
    let scaled = if exp & 1 == 0 { 0x100 | (fraction >> 44) } else { 0x80 | (fraction >> 45) };
    let result_exp = ((3 * 127 - 1 - exp) / 2) as u32;
    let estimate = recip_sqrt_estimate(scaled as u32);
    f32::from_bits((result_exp & 0xFF) << 23 | (estimate & 0xFF) << 15)
}

fn recip_sqrt_estimate(a: u32) -> u32 {
    let a = if a < 256 { a * 2 + 1 } else { ((a >> 1) << 1) * 2 + 2 } as u64;
    let mut b = 512u64;
    while a * (b + 1) * (b + 1) < 1 << 28 {
        b += 1;
    }
    ((b + 1) / 2) as u32
}

/// Single-precision libm, called so LLVM can't merge a sin and a cos into `__sincosf_stret`, whose last bit differs.
pub fn sinf(x: f32) -> f32 {
    std::hint::black_box(x).sin()
}
pub fn cosf(x: f32) -> f32 {
    std::hint::black_box(x).cos()
}

/// A column-major 3x3 matrix.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct M3 {
    pub cols: [V3; 3],
}

impl M3 {
    pub fn new(c0: V3, c1: V3, c2: V3) -> Self {
        Self { cols: [c0, c1, c2] }
    }

    pub fn transpose(self) -> Self {
        let [a, b, c] = self.cols;
        Self::new(v3(a.x, b.x, c.x), v3(a.y, b.y, c.y), v3(a.z, b.z, c.z))
    }

    /// libsystem_m's `__invert_f3`, instruction for instruction.
    pub fn inverse(self) -> Self {
        let [a, b, c] = self.cols;
        // FNMUL is the rounded product negated; FNMADD(n, m, a) is fma(-n, m, -a), which differs from -fma for zeros.
        let s17 = fma(c.z, b.y, -(c.y * b.z));
        let s18 = -(c.y * a.z);
        let s19 = fma(-a.y, c.z, -s18);
        let s18 = fma(c.z, a.y, s18);
        let s20 = fma(b.z, a.y, -(b.y * a.z));
        let s16 = fma(-b.x, c.z, c.x * b.z);
        let s21 = fma(a.x, c.z, -(c.x * a.z));
        let s4 = fma(-a.x, b.z, b.x * a.z);
        let s5 = fma(b.x, c.y, -(c.x * b.y));
        let s6 = fma(-a.x, c.y, c.x * a.y);
        let s3 = fma(a.x, b.y, -(b.x * a.y));
        let det = fma(c.x, s20, fma(a.x, s17, -(s18 * b.x)));
        let r = 1.0 / det;
        Self::new(v3(s17, s19, s20) * r, v3(s16, s21, s4) * r, v3(s5, s6, s3) * r)
    }
}

impl Mul<V3> for M3 {
    type Output = V3;
    /// `simd_mul`: the first column scaled, the others fused in.
    fn mul(self, v: V3) -> V3 {
        let [a, b, c] = self.cols;
        v3(fma(c.x, v.z, fma(b.x, v.y, a.x * v.x)), fma(c.y, v.z, fma(b.y, v.y, a.y * v.x)), fma(c.z, v.z, fma(b.z, v.y, a.z * v.x)))
    }
}

/// A column-major 4x4 matrix, `simd_float4x4`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct M4 {
    pub cols: [V4; 4],
}

impl M4 {
    pub const IDENTITY: Self =
        Self { cols: [v4(1.0, 0.0, 0.0, 0.0), v4(0.0, 1.0, 0.0, 0.0), v4(0.0, 0.0, 1.0, 0.0), v4(0.0, 0.0, 0.0, 1.0)] };

    pub fn new(c0: V4, c1: V4, c2: V4, c3: V4) -> Self {
        Self { cols: [c0, c1, c2, c3] }
    }

    /// `simd_float4x4(diagonal:)`.
    pub fn diagonal(d: V4) -> Self {
        Self::new(v4(d.x, 0.0, 0.0, 0.0), v4(0.0, d.y, 0.0, 0.0), v4(0.0, 0.0, d.z, 0.0), v4(0.0, 0.0, 0.0, d.w))
    }

    pub fn translation(t: V3) -> Self {
        let mut m = Self::IDENTITY;
        m.cols[3] = t.extend(1.0);
        m
    }

    /// `simd_float4x4(simd_quatf)`: `simd_matrix4x4` with clang's contractions.
    pub fn from_quat(q: Quat) -> Self {
        let V4 { x, y, z, w } = q.vector;
        let c00 = fma(w, w, fma(-z, z, fma(x, x, -(y * y))));
        let c11 = fma(-x, x, fma(w, w, fma(y, y, -(z * z))));
        let c22 = fma(-y, y, fma(-x, x, fma(z, z, w * w)));
        Self::new(
            v4(c00, 2.0 * fma(x, y, z * w), 2.0 * fma(x, z, -(y * w)), 0.0),
            v4(2.0 * fma(x, y, -(z * w)), c11, 2.0 * fma(y, z, x * w), 0.0),
            v4(2.0 * fma(z, x, y * w), 2.0 * fma(y, z, -(x * w)), c22, 0.0),
            v4(0.0, 0.0, 0.0, 1.0),
        )
    }

    /// The upper 3x3, as `simd_float3x3(columns.0.xyz, ...)`.
    pub fn upper(self) -> M3 {
        M3::new(self.cols[0].xyz(), self.cols[1].xyz(), self.cols[2].xyz())
    }

    pub fn origin(self) -> V3 {
        self.cols[3].xyz()
    }
}

impl Mul<V4> for M4 {
    type Output = V4;
    fn mul(self, v: V4) -> V4 {
        let [a, b, c, d] = self.cols;
        let row = |a: f32, b: f32, c: f32, d: f32| fma(d, v.w, fma(c, v.z, fma(b, v.y, a * v.x)));
        v4(row(a.x, b.x, c.x, d.x), row(a.y, b.y, c.y, d.y), row(a.z, b.z, c.z, d.z), row(a.w, b.w, c.w, d.w))
    }
}

impl Mul for M4 {
    type Output = M4;
    fn mul(self, o: M4) -> M4 {
        M4::new(self * o.cols[0], self * o.cols[1], self * o.cols[2], self * o.cols[3])
    }
}

/// `simd_quatf`: imaginary parts then the real one.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Quat {
    pub vector: V4,
}

impl Quat {
    /// `simd_quaternion(angle, axis)`: the header calls sinf and cosf of the half angle.
    pub fn angle_axis(angle: f32, axis: V3) -> Self {
        let s = sinf(angle / 2.0);
        Self { vector: (axis * s).extend(cosf(angle / 2.0)) }
    }

    fn from_parts(imag: V3, real: f32) -> Self {
        Self { vector: imag.extend(real) }
    }

    fn reduced(from: V3, to: V3) -> Self {
        let half = normalize(from + to);
        Self::from_parts(cross(from, half), dot(from, half))
    }

    /// `simd_quaternion(from, to)` for unit vectors.
    pub fn from_to(from: V3, to: V3) -> Self {
        if dot(from, to) >= 0.0 {
            return Self::reduced(from, to);
        }
        let half = normalize(from) + normalize(to);
        if length_squared(half) <= f32::from_bits(0x2880_0000) {
            let a = from.abs();
            let axis = if a.x <= a.y && a.x <= a.z {
                v3(1.0, 0.0, 0.0)
            } else if a.y <= a.z {
                v3(0.0, 1.0, 0.0)
            } else {
                v3(0.0, 0.0, 1.0)
            };
            return Self::from_parts(normalize(cross(from, axis)), 0.0);
        }
        let half = normalize(half);
        Self::reduced(from, half).mul(Self::reduced(half, to))
    }

    /// `simd_mul(p, q)` with the header's contractions.
    pub fn mul(self, q: Quat) -> Quat {
        let p = self.vector;
        let q4 = q.vector;
        let (a, b, c) = (v4(q4.w, -q4.z, q4.y, -q4.x), v4(q4.z, q4.w, -q4.x, -q4.y), v4(-q4.y, q4.x, q4.w, -q4.z));
        let lane = |a: f32, b: f32, c: f32, q: f32| fma(p.x, a, p.y * b) + fma(p.z, c, p.w * q);
        Quat { vector: v4(lane(a.x, b.x, c.x, q4.x), lane(a.y, b.y, c.y, q4.y), lane(a.z, b.z, c.z, q4.z), lane(a.w, b.w, c.w, q4.w)) }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rsqrt_estimate_is_frsqrte() {
        #[cfg(target_arch = "aarch64")]
        {
            let mut x = 1e-30f32;
            while x < 1e30 {
                for k in 0..37 {
                    let v = x * (1.0 + k as f32 / 37.0);
                    let hw = unsafe { std::arch::aarch64::vrsqrtes_f32(v) };
                    assert_eq!(rsqrt_estimate(v).to_bits(), hw.to_bits(), "{v}");
                }
                x *= 1.7;
            }
        }
        assert_eq!(normalize(v3(0.0, 1.0, 0.0)).y, rsqrt(1.0));
    }
}
