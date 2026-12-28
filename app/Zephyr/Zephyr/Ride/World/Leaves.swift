// Ride/World/Leaves.swift
// Zephyr
//
// Canopies as real trees read: hundreds of see-through leaf-cluster cards over a darker inner mass, shaded as one
// rounded volume. Card uv packs the texture coordinate with a tint and a height.

import Foundation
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
