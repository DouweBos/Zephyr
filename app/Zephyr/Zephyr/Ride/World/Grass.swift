// Ride/World/Grass.swift
// Zephyr
//
// Grass round the rider in 48 m patches, rebuilt as they ride: crossed cards of photographed grass, each standing on the drawn
// ground (the 4 m terrain triangles, not the smooth height field), so none float or sink.

import CoreGraphics
import Foundation
import ImageIO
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
                if let road = map.nearestRoad(x: x, y: y), road.distanceM < WorldMap.roadHalfWidth + 2.4 { continue }
                let sample = ground.sample(x, y)
                guard sample.height > 3.5, sample.height < 1250, sample.normalY > 0.82 else { continue }
                let base = SIMD3(Float(x), Float(sample.height - 0.02), Float(-y))
                // Verges and rough patches grow long and go to seed; the rest is grazed short.
                let roadside = map.nearestRoad(x: x, y: y)?.distanceM ?? 99
                let rough = max(smoothstep(0.45, 0.7, Noise.value(x / 14, y / 14, seed: 5)),
                                smoothstep(14, 8, roadside) * smoothstep(6.9, 7.2, roadside))
                let tall = Float(0.6 + 0.5 * Noise.value(x / 4, y / 4, seed: 3)) * Float(1 + 1.6 * rough)
                let angle = Float.random(in: 0..<Float.pi, using: &rng)
                let height = Float.random(in: 0.22...0.36, using: &rng) * tall
                let flowers = Double.random(in: 0..<1, using: &rng) < 0.05 + 0.3 * rough
                mesh.grassCard(at: base, angle: angle, width: Float.random(in: 0.6...0.95, using: &rng), height: height,
                               column: flowers ? GrassTexture.flowerColumn : Int.random(in: 0..<GrassTexture.flowerColumn, using: &rng))
                // Long grass gets a crossing card, so it has body from every side.
                if rough > 0.4 {
                    mesh.grassCard(at: base, angle: angle + .pi / 2, width: Float.random(in: 0.5...0.8, using: &rng),
                                   height: height * 0.9, column: Int.random(in: 0..<GrassTexture.flowerColumn, using: &rng))
                }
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
    /// `column` picks one of the texture's four columns: three photographed clumps, then the flower stalks.
    mutating func grassCard(at base: SIMD3<Float>, angle: Float, width: Float, height: Float, column: Int) {
        let side = SIMD3(cos(angle), 0, sin(angle)) * width / 2
        let up = SIMD3<Float>(0, height, 0)
        let normal = SIMD3<Float>(0, 1, 0)
        // Inset a little so mipmaps don't bleed the next column in.
        let u0 = (Float(column) + 0.01) / Float(GrassTexture.columns), u1 = (Float(column) + 0.99) / Float(GrassTexture.columns)
        let a = vertex(base - side, normal, [u0, 0]), b = vertex(base + side, normal, [u1, 0])
        let c = vertex(base + side + up, normal, [u1, 1]), d = vertex(base - side + up, normal, [u0, 1])
        triangle(a, b, c)
        triangle(a, c, d)
        triangle(a, c, b)
        triangle(a, d, c)
    }
}

/// The blade texture, four 512 px columns on a clear background: three clumps of photographed grass
/// (`grass_clumps.png`, cut by `scripts/cut-foliage.py`), then stems with seed heads and white blossom, drawn at full
/// white so the shader can tell blossom from leaf. Drawn blades stand in if the photo is missing.
nonisolated enum GrassTexture {
    static let columns = 4, flowerColumn = 3

    static func image(column: Int = 512, height: Int = 512) -> CGImage? {
        let width = column * columns
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var rng = SeededRandom(seed: 42)
        let col = Double(column), h = Double(height), flowers = Double(column * flowerColumn)
        func blade(_ x: Double, top: Double, bend: Double, base: Double, grey: Double) {
            context.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
            context.beginPath()
            context.move(to: CGPoint(x: x - base, y: 0))
            context.addQuadCurve(to: CGPoint(x: x + bend, y: top), control: CGPoint(x: x - base * 0.6, y: top * 0.6))
            context.addQuadCurve(to: CGPoint(x: x + base, y: 0), control: CGPoint(x: x + base * 0.6 + bend * 0.4, y: top * 0.55))
            context.closePath()
            context.fillPath()
        }
        let photo = Bundle.main.url(forResource: "grass_clumps", withExtension: "png")
            .flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        if let photo {
            context.draw(photo, in: CGRect(x: 0, y: 0, width: flowers, height: h))
        } else {
            for _ in 0..<390 {
                blade(Double.random(in: 0.01...0.99, using: &rng) * flowers, top: Double.random(in: 0.35...0.98, using: &rng) * h,
                      bend: Double.random(in: -0.16...0.16, using: &rng) * col, base: Double.random(in: 0.004...0.009, using: &rng) * col,
                      grey: Double.random(in: 0.55...0.92, using: &rng))
            }
        }
        // Grass under the stalks, so flower cards stand in it too.
        if let clump = photo?.cropping(to: CGRect(x: column, y: 0, width: column, height: height)) {
            let under = CGRect(x: flowers, y: 0, width: col, height: h * 0.5)
            context.draw(clump, in: under)
            // Darkened below blossom white, so the shader doesn't take a bright blade for a flower.
            context.saveGState()
            context.setBlendMode(.sourceAtop)
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.18))
            context.fill(under)
            context.restoreGState()
        } else {
            for _ in 0..<40 {
                blade(flowers + Double.random(in: 0.03...0.97, using: &rng) * col, top: Double.random(in: 0.2...0.55, using: &rng) * h,
                      bend: Double.random(in: -0.1...0.1, using: &rng) * col, base: Double.random(in: 0.004...0.008, using: &rng) * col,
                      grey: Double.random(in: 0.55...0.85, using: &rng))
            }
        }
        stalks(in: context, from: flowers, column: col, height: h, rng: &rng)
        return context.makeImage()
    }

    /// Stems with seed heads and umbels of blossom across one column.
    private static func stalks(in context: CGContext, from flowers: Double, column col: Double, height h: Double,
                               rng: inout SeededRandom) {
        for k in 0..<9 {
            let x = flowers + (Double(k) + Double.random(in: 0.2...0.8, using: &rng)) / 9 * col
            let top = Double.random(in: 0.6...0.97, using: &rng) * h, lean = Double.random(in: -0.05...0.05, using: &rng) * col
            context.setStrokeColor(CGColor(srgbRed: 0.6, green: 0.6, blue: 0.6, alpha: 1))
            context.setLineWidth(2)
            context.move(to: CGPoint(x: x, y: 0))
            context.addQuadCurve(to: CGPoint(x: x + lean, y: top), control: CGPoint(x: x, y: top * 0.6))
            context.strokePath()
            if k % 3 == 0 {
                // A seed head: a narrow spike the shader tints like the grass.
                context.setFillColor(CGColor(srgbRed: 0.85, green: 0.85, blue: 0.85, alpha: 1))
                context.fillEllipse(in: CGRect(x: x + lean - 4, y: top - 6, width: 8, height: 34))
            } else {
                // An umbel of small white flowers.
                context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                for _ in 0..<16 {
                    let a = Double.random(in: 0..<(2 * .pi), using: &rng), r = Double.random(in: 0...22, using: &rng)
                    context.fillEllipse(in: CGRect(x: x + lean + cos(a) * r - 6, y: top + sin(a) * r * 0.6 - 6, width: 12, height: 12))
                }
            }
        }
    }
}
