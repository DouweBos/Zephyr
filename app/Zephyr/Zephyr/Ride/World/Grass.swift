// Ride/World/Grass.swift
// Zephyr
//
// Grass round the rider in 48 m patches, rebuilt as they ride: crossed cards of drawn blades, each standing on the drawn
// ground (the 4 m terrain triangles, not the smooth height field), so none float or sink.

import CoreGraphics
import Foundation
import simd
import ZephyrKit

nonisolated struct GrassKey: Hashable, Sendable {
    let x: Int
    let y: Int

    static let size = 48.0

    static func wanted(around x: Double, _ y: Double) -> Set<GrassKey> {
        let cx = Int(floor(x / size)), cy = Int(floor(y / size))
        var out = Set<GrassKey>()
        for dx in -1...1 {
            for dy in -1...1 { out.insert(GrassKey(x: cx + dx, y: cy + dy)) }
        }
        return out
    }
}

nonisolated enum Grass {
    static let spacing = 0.42

    static func build(_ key: GrassKey, map: WorldMap = .aeolia) -> WorldMesh {
        var mesh = WorldMesh()
        var rng = SeededRandom(seed: UInt64(bitPattern: Int64(key.x &* 92_837_111 ^ key.y &* 689_287_499)))
        let count = Int(GrassKey.size / spacing)
        let minX = Double(key.x) * GrassKey.size, minY = Double(key.y) * GrassKey.size
        let ground = DrawnGround(map: map, minX: minX, minY: minY, size: GrassKey.size)
        for j in 0..<count {
            for i in 0..<count {
                let x = minX + (Double(i) + Double.random(in: 0...1, using: &rng)) * spacing
                let y = minY + (Double(j) + Double.random(in: 0...1, using: &rng)) * spacing
                let keep = Double.random(in: 0..<1, using: &rng)
                let patchiness = 0.8 + 0.2 * Noise.value(x / 9, y / 9)
                guard keep < patchiness else { continue }
                if let road = map.nearestRoad(x: x, y: y), road.distanceM < WorldMap.roadHalfWidth + 0.9 { continue }
                let sample = ground.sample(x, y)
                guard sample.height > 3.5, sample.height < 900, sample.normalY > 0.82 else { continue }
                let base = SIMD3(Float(x), Float(sample.height - 0.02), Float(-y))
                let tall = Float(0.55 + 0.6 * Noise.value(x / 5, y / 5, seed: 3))
                let angle = Float.random(in: 0..<Float.pi, using: &rng)
                mesh.grassCard(at: base, angle: angle, width: Float.random(in: 0.6...0.95, using: &rng),
                               height: Float.random(in: 0.22...0.36, using: &rng) * tall)
            }
        }
        return mesh
    }
}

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

nonisolated extension WorldMesh {
    /// An upright quad wound both ways, each side lit with an upward normal like the lawn round it (a double-sided
    /// material would flip the back's normal and darken it). uv runs across (x) and up (y).
    mutating func grassCard(at base: SIMD3<Float>, angle: Float, width: Float, height: Float) {
        let side = SIMD3(cos(angle), 0, sin(angle)) * width / 2
        let up = SIMD3<Float>(0, height, 0)
        let normal = SIMD3<Float>(0, 1, 0)
        let a = vertex(base - side, normal, [0, 0]), b = vertex(base + side, normal, [1, 0])
        let c = vertex(base + side + up, normal, [1, 1]), d = vertex(base - side + up, normal, [0, 1])
        triangle(a, b, c)
        triangle(a, c, d)
        triangle(a, c, b)
        triangle(a, d, c)
    }
}

/// The blade texture: a few dozen tapered, curving blades in greys the shader tints, on a clear background.
nonisolated enum GrassTexture {
    static func image(width: Int = 512, height: Int = 256) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var rng = SeededRandom(seed: 42)
        let w = Double(width), h = Double(height)
        for _ in 0..<70 {
            let x = Double.random(in: 0.04...0.96, using: &rng) * w
            let top = Double.random(in: 0.45...0.98, using: &rng) * h
            let bend = Double.random(in: -0.12...0.12, using: &rng) * w
            let half = Double.random(in: 0.006...0.012, using: &rng) * w
            let grey = Double.random(in: 0.65...1, using: &rng)
            context.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
            context.beginPath()
            context.move(to: CGPoint(x: x - half, y: 0))
            context.addQuadCurve(to: CGPoint(x: x + bend, y: top), control: CGPoint(x: x - half * 0.6, y: top * 0.6))
            context.addQuadCurve(to: CGPoint(x: x + half, y: 0), control: CGPoint(x: x + half * 0.6 + bend * 0.4, y: top * 0.55))
            context.closePath()
            context.fillPath()
        }
        return context.makeImage()
    }
}
