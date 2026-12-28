// Ride/World/DrawnGround.swift
// Zephyr
//
// The ground as the finest terrain tiles draw it, so scenery stands on the 4 m triangles Zephyr World is sent rather
// than floating or sinking against the smooth height field.

import Foundation
import simd
import ZephyrKit

/// The ground as the finest terrain tiles draw it: heights on the 4 m lattice, split into the same triangles.
/// Heights over a region are worked out once up front.
nonisolated struct DrawnGround {
    let map: WorldMap
    static let step = 4.0
    private let i0: Int, j0: Int, n: Int
    private let heights: [Double]

    init(map: WorldMap, minX: Double, minY: Double, size: Double) {
        self.map = map
        i0 = Int(floor(minX / Self.step)) - 1
        j0 = Int(floor(minY / Self.step)) - 1
        n = Int(size / Self.step) + 4
        var heights = [Double](repeating: 0, count: n * n)
        for j in 0..<n {
            for i in 0..<n { heights[j * n + i] = map.height(x: Double(i0 + i) * Self.step, y: Double(j0 + j) * Self.step) }
        }
        self.heights = heights
    }

    private func lattice(_ i: Int, _ j: Int) -> Double {
        let li = i - i0, lj = j - j0
        guard li >= 0, lj >= 0, li < n, lj < n else { return map.height(x: Double(i) * Self.step, y: Double(j) * Self.step) }
        return heights[lj * n + li]
    }

    func sample(_ x: Double, _ y: Double) -> (height: Double, normalY: Float) {
        let gx = x / Self.step, gy = y / Self.step
        let i = Int(floor(gx)), j = Int(floor(gy))
        let fx = gx - Double(i), fy = gy - Double(j)
        let a = lattice(i, j), b = lattice(i + 1, j), c = lattice(i + 1, j + 1), d = lattice(i, j + 1)
        let h: Double, sx: Double, sy: Double
        if fx >= fy {
            h = a + (b - a) * fx + (c - b) * fy
            sx = b - a
            sy = c - b
        } else {
            h = a + (d - a) * fy + (c - d) * fx
            sx = c - d
            sy = d - a
        }
        let normal = simd_normalize(SIMD3(Float(-sx / Self.step), 1, Float(sy / Self.step)))
        return (h, normal.y)
    }
}
