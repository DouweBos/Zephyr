// Ride/World/Leaves.swift
// Zephyr
//
// Canopies as real trees read: hundreds of see-through leaf-cluster cards over a darker inner mass, shaded as one
// rounded volume. Card uv packs the texture coordinate with a tint and a height (see leafCardSurface).

import CoreGraphics
import Foundation
import ImageIO
import simd
import ZephyrKit

nonisolated enum Leaves {
    /// One canopy lobe: cards scattered over an ellipsoid's surface.
    struct Lobe {
        let center: SIMD3<Float>, radii: SIMD3<Float>, tint: Float
    }

    /// Cards over `lobes`, shaded as if the canopy were one ball round `middle`; `size` is a card's edge in metres.
    static func canopy(_ lobes: [Lobe], middle: SIMD3<Float>, cardsPerSquareMetre: Float = 0.9, size: ClosedRange<Float>,
                       seed: UInt64) -> WorldMesh {
        var mesh = WorldMesh()
        var rng = SeededRandom(seed: seed)
        let low = lobes.map { $0.center.y - $0.radii.y }.min() ?? 0
        let high = lobes.map { $0.center.y + $0.radii.y }.max() ?? 1
        for lobe in lobes {
            let r = lobe.radii
            // An ellipsoid's surface area (Thomsen's approximation).
            let p: Float = 1.6
            let area = 4 * Float.pi * pow((pow(r.x * r.y, p) + pow(r.y * r.z, p) + pow(r.x * r.z, p)) / 3, 1 / p)
            for _ in 0..<Int(area * cardsPerSquareMetre) {
                // A uniform direction, pushed in or out a little so the surface isn't a shell.
                let z = Float.random(in: -1...1, using: &rng), a = Float.random(in: 0..<(2 * .pi), using: &rng)
                let s = (1 - z * z).squareRoot()
                let dir = SIMD3(s * cos(a), z, s * sin(a))
                let at = lobe.center + dir * r * Float.random(in: 0.78...1.04, using: &rng)
                // Mostly the lobe's own surface normal, so tall, slim crowns light from the side, not from below.
                let normal = simd_normalize(simd_normalize(at - middle) * 0.4 + simd_normalize(dir / r) * 0.6)
                let tint = min(1, max(0, lobe.tint + Float.random(in: -0.25...0.25, using: &rng)))
                let height = (at.y - low) / max(high - low, 0.01)
                card(&mesh, at: at, facing: dir, size: Float.random(in: size, using: &rng),
                     roll: Float.random(in: 0..<(2 * .pi), using: &rng), normal: normal, tint: tint, height: height)
            }
        }
        return mesh
    }

    /// A square card roughly facing `facing`, wound both ways so it shows from behind without flipping its light.
    static func card(_ mesh: inout WorldMesh, at center: SIMD3<Float>, facing: SIMD3<Float>, size: Float, roll: Float, // swiftlint:disable:this function_parameter_count line_length
                     normal: SIMD3<Float>, tint: Float, height: Float) {
        let helper: SIMD3<Float> = abs(facing.y) > 0.9 ? [1, 0, 0] : [0, 1, 0]
        var u = simd_normalize(simd_cross(helper, facing)), v = simd_cross(facing, u)
        (u, v) = (u * cos(roll) + v * sin(roll), v * cos(roll) - u * sin(roll))
        u *= size / 2
        v *= size / 2
        let t = Float(Int(tint * 7.99)) * 2, h = Float(Int(height * 7.99)) * 2
        let ids = [center - u - v, center + u - v, center + u + v, center - u + v].enumerated().map { k, p in
            mesh.vertex(p, normal, SIMD2(Float(k == 1 || k == 2 ? 1 : 0) + t, Float(k >= 2 ? 1 : 0) + h))
        }
        mesh.triangle(ids[0], ids[1], ids[2])
        mesh.triangle(ids[0], ids[2], ids[3])
        mesh.triangle(ids[0], ids[2], ids[1])
        mesh.triangle(ids[0], ids[3], ids[2])
    }
}

/// A cluster of leaves on a twig, drawn once: grey for the shader to tint, alpha where there's leaf.
nonisolated enum LeafTexture {
    /// Needles: a few sprigs of thin strokes radiating from their twigs, for conifers.
    static func needles(size: Int = 512, seed: UInt64 = 9) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var rng = SeededRandom(seed: seed)
        let s = Double(size)
        context.setLineCap(.round)
        for _ in 0..<14 {
            let start = CGPoint(x: Double.random(in: 0.15...0.85, using: &rng) * s, y: Double.random(in: 0.15...0.85, using: &rng) * s)
            let a = Double.random(in: 0..<(2 * .pi), using: &rng), length = Double.random(in: 0.25...0.4, using: &rng) * s
            for k in 0..<26 {
                let t = Double(k) / 26, twig = CGPoint(x: start.x + cos(a) * length * t, y: start.y + sin(a) * length * t)
                let grey = Double.random(in: 0.5...0.95, using: &rng)
                context.setStrokeColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
                context.setLineWidth(3)
                for side: Double in [-1, 1] {
                    let b = a + side * Double.random(in: 0.6...1.1, using: &rng), n = (1 - t * 0.6) * s * 0.07
                    context.move(to: twig)
                    context.addLine(to: CGPoint(x: twig.x + cos(b) * n, y: twig.y + sin(b) * n))
                    context.strokePath()
                }
            }
        }
        return context.makeImage()
    }

    /// A cluster of photographed leaves (`leaf_sprites.png`, cut by `scripts/cut-foliage.py`), drawn ones if it's missing.
    static func image(size: Int = 512, leaves: Int = 110, seed: UInt64 = 7) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var rng = SeededRandom(seed: seed)
        let s = Double(size), middle = CGPoint(x: s / 2, y: s / 2)
        let sprites = photoLeaves()
        for _ in 0..<leaves {
            // Denser towards the middle, so the card's edge breaks up instead of ending in a line.
            let r = pow(Double.random(in: 0...1, using: &rng), 0.7) * s * 0.42
            let a = Double.random(in: 0..<(2 * .pi), using: &rng)
            let length = Double.random(in: 0.07...0.12, using: &rng) * s, width = length * Double.random(in: 0.38...0.5, using: &rng)
            let grey = Double.random(in: 0.55...1, using: &rng)
            context.saveGState()
            context.translateBy(x: middle.x + cos(a) * r, y: middle.y + sin(a) * r)
            context.rotate(by: a + Double.random(in: -0.9...0.9, using: &rng))
            if !sprites.isEmpty {
                let sprite = sprites[Int.random(in: 0..<sprites.count, using: &rng)]
                let rect = CGRect(x: -length * 0.05, y: -length * 0.27, width: length * 1.1, height: length * 0.55)
                // Shaded in its own layer, so darkening it leaves the leaves under it alone.
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                context.draw(sprite, in: rect)
                context.setBlendMode(.sourceAtop)
                context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1 - grey))
                context.fill(rect)
                context.endTransparencyLayer()
                context.restoreGState()
                continue
            }
            let leaf = CGMutablePath()
            leaf.move(to: CGPoint(x: 0, y: 0))
            leaf.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.45, y: width))
            leaf.addQuadCurve(to: CGPoint(x: 0, y: 0), control: CGPoint(x: length * 0.45, y: -width))
            context.addPath(leaf)
            context.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
            context.fillPath()
            // The midrib, a touch darker.
            context.setStrokeColor(CGColor(srgbRed: grey * 0.8, green: grey * 0.8, blue: grey * 0.8, alpha: 1))
            context.setLineWidth(1)
            context.move(to: CGPoint(x: length * 0.05, y: 0))
            context.addLine(to: CGPoint(x: length * 0.9, y: 0))
            context.strokePath()
            context.restoreGState()
        }
        return context.makeImage()
    }

    private static func photoLeaves() -> [CGImage] {
        guard let url = Bundle.main.url(forResource: "leaf_sprites", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return [] }
        let cell = sheet.height * 2
        return (0..<sheet.width / cell).compactMap { sheet.cropping(to: CGRect(x: $0 * cell, y: 0, width: cell, height: sheet.height)) }
    }
}
