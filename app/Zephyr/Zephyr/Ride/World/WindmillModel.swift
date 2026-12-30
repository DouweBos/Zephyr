// Ride/World/WindmillModel.swift
// Zephyr
//
// A Dutch smock mill's latticed sails on their stocks, turned by Zephyr World at the hub; the mill itself is a modelled
// file (world/assets/models/buildings/smock_mill). Sails face -z, the mill's ground at y = 0.

import simd

nonisolated extension Scenery {
    static let windmillCap: Float = 19.5
    /// Where the windshaft meets the sails, in the mill's frame: the sails turn about z through here.
    static let windmillHub = SIMD3<Float>(0, windmillCap + 1.2, -4.0)

    /// The four sails round the hub (at the origin), in the miller's rest position, an X; two clothed, two bare lattice.
    static func makeWindmillSails() -> SceneryMeshes {
        var out = SceneryMeshes()
        for k in 0..<4 {
            let angle = Float(k) * .pi / 2 + .pi / 4
            let along = SIMD3<Float>(cos(angle), sin(angle), 0), across = SIMD3<Float>(-sin(angle), cos(angle), 0)
            let face = SIMD3<Float>(0, 0, -0.45)
            out.iron.append(beam(face, face + along * 13.5, 0.32))
            out.append(sail(along: along, across: across, length: 11.1, clothed: k % 2 == 0), transform: translation(face + along * 2.2))
        }
        return out
    }

    /// One sail: a lattice of bars along the stock's trailing side, with a narrow leading board; clothed sails carry a
    /// white cloth over the lattice.
    private static func sail(along: SIMD3<Float>, across: SIMD3<Float>, length: Float, clothed: Bool) -> SceneryMeshes {
        var out = SceneryMeshes()
        let start = SIMD3<Float>.zero, width: Float = 2.4
        for offset in [0.25, width] as [Float] {
            out.wall.append(beam(start + across * offset, start + across * offset + along * length, 0.11))
        }
        out.wall.append(beam(start - across * 0.25, start - across * 0.25 + along * length, 0.08))
        for bar in 0...20 {
            let p = start + along * (Float(bar) / 20 * length)
            out.wall.append(beam(p - across * 0.5, p + across * width, 0.07))
        }
        if clothed {
            let centre = start + along * (length * 0.52) + across * (width / 2 + 0.1) + [0, 0, -0.08]
            let rotation = simd_float4x4(simd_quatf(angle: atan2(along.y, along.x) - .pi / 2, axis: [0, 0, 1]))
            out.wall.append(WorldMesh.box(.zero, size: [width - 0.2, length * 0.9, 0.04]).transformed(rotation, offset: centre))
        }
        return out
    }

    private static func translation(_ offset: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(offset, 1)
        return m
    }

    /// A square timber from `a` to `b`.
    static func beam(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ thickness: Float) -> WorldMesh {
        let d = b - a, length = simd_length(d)
        guard length > 1e-4 else { return WorldMesh() }
        let rotation = simd_float4x4(simd_quatf(from: [0, 1, 0], to: d / length))
        return WorldMesh.box(.zero, size: [thickness, length, thickness]).transformed(rotation, offset: (a + b) / 2)
    }
}
