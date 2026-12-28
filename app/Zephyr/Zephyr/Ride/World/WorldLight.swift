// Ride/World/WorldLight.swift
// Zephyr
//
// The world's low afternoon sun, which Zephyr World is told at hello and the Garage's turntable is lit by.

import simd

nonisolated enum WorldLight {
    /// Towards the sun: low, about 20°, so shadows run long across the road as in late afternoon.
    static let sunDirection = simd_normalize(SIMD3<Float>(-0.62, 0.34, 0.7))
}
