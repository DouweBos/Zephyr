//! Swift's numeric idioms the port leans on: floating strides (each value one FMA from the start, as
//! `addingProduct` steps them) and libm's sin and cos kept apart so LLVM can't merge them into `__sincos_stret`.

/// `stride(from:to:by:)` over Doubles.
pub fn stride_to(start: f64, end: f64, by: f64) -> impl Iterator<Item = f64> {
    (0u64..).map(move |i| if i == 0 { start } else { (i as f64).mul_add(by, start) }).take_while(move |&v| if by > 0.0 { v < end } else { v > end })
}

/// `stride(from:through:by:)` over Doubles.
pub fn stride_through(start: f64, end: f64, by: f64) -> impl Iterator<Item = f64> {
    (0u64..).map(move |i| if i == 0 { start } else { (i as f64).mul_add(by, start) }).take_while(move |&v| if by > 0.0 { v <= end } else { v >= end })
}

/// `stride(from:to:by:)` over Floats.
pub fn stride_to_f32(start: f32, end: f32, by: f32) -> impl Iterator<Item = f32> {
    (0u32..).map(move |i| if i == 0 { start } else { (i as f32).mul_add(by, start) }).take_while(move |&v| if by > 0.0 { v < end } else { v > end })
}

/// `stride(from:through:by:)` over Floats.
pub fn stride_through_f32(start: f32, end: f32, by: f32) -> impl Iterator<Item = f32> {
    (0u32..).map(move |i| if i == 0 { start } else { (i as f32).mul_add(by, start) }).take_while(move |&v| if by > 0.0 { v <= end } else { v >= end })
}

pub fn sind(x: f64) -> f64 {
    std::hint::black_box(x).sin()
}

pub fn cosd(x: f64) -> f64 {
    std::hint::black_box(x).cos()
}

#[cfg(test)]
mod tests {
    #[test]
    fn strides_end_as_swift_does() {
        assert_eq!(super::stride_through(0.0, 4096.0, 512.0).count(), 9);
        assert_eq!(super::stride_to(0.0, 4096.0, 512.0).count(), 8);
    }
}
