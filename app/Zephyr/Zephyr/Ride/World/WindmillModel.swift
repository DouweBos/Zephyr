// Ride/World/WindmillModel.swift
// Zephyr
//
// A Dutch smock mill (stellingmolen): a brick base, a wooden stage round it, a tapering thatched octagonal smock,
// a boat-shaped cap, latticed sails on their stocks and the tail pole down to the stage. Sails face -z, ground at y = 0.

import simd

nonisolated extension Scenery {
    static func makeWindmill() -> SceneryMeshes {
        var out = SceneryMeshes()
        let stage: Float = 6, capBase = windmillCap
        // Brick base, two storeys, with a door and windows in white frames.
        out.rock.append(.loft([[0, -0.6, 0], [0, stage, 0]], radii: [[4.6, 4.6], [4.3, 4.3]], sides: 8))
        for k in 0..<4 {
            let angle = Float(k) * .pi / 2 + .pi / 8
            let normal = SIMD3<Float>(sin(angle), 0, cos(angle))
            let y: Float = k == 0 ? 1.2 : 3.6, size: SIMD3<Float> = k == 0 ? [1.6, 2.4, 0.2] : [1.0, 1.3, 0.2]
            out.wall.append(.box(.zero, size: size + [0.3, 0.3, 0]).transformed(facing(normal), offset: normal * 4.4 + [0, y, 0]))
            out.glass.append(.box(.zero, size: size).transformed(facing(normal), offset: normal * 4.5 + [0, y, 0]))
        }
        // The stage: a wooden deck on struts, railed, where the miller sets the sails.
        out.trunk.append(.loft([[0, stage, 0], [0, stage + 0.3, 0]], radii: [[7, 7], [7, 7]], sides: 8))
        for k in 0..<8 {
            let angle = Float(k) * .pi / 4
            let rim = SIMD3<Float>(sin(angle), 0, cos(angle))
            out.trunk.append(beam(rim * 4.3 + [0, stage - 2.6, 0], rim * 6.6 + [0, stage, 0], 0.22))
            out.trunk.append(beam(rim * 6.8 + [0, stage + 0.3, 0], rim * 6.8 + [0, stage + 1.3, 0], 0.14))
            let next = SIMD3<Float>(sin(angle + .pi / 4), 0, cos(angle + .pi / 4))
            out.trunk.append(beam(rim * 6.8 + [0, stage + 1.25, 0], next * 6.8 + [0, stage + 1.25, 0], 0.12))
        }
        // The smock: thatch tapering up its eight sides to a white cap ring, a few windows in white frames.
        out.trunk.append(.loft([[0, stage, 0], [0, capBase, 0]], radii: [[4.1, 4.1], [2.6, 2.6]], sides: 8))
        out.wall.append(.loft([[0, capBase - 0.1, 0], [0, capBase + 0.35, 0]], radii: [[2.9, 2.9], [2.9, 2.9]], sides: 16))
        for (y, angle) in [(10.0, 0.4), (14.5, 2.6), (12.0, 4.4)] as [(Float, Float)] {
            let r = 4.1 - (y - stage) / (capBase - stage) * 1.5 + 0.05
            let normal = SIMD3<Float>(sin(angle), 0, cos(angle))
            out.wall.append(.box(.zero, size: [0.9, 1.1, 0.16]).transformed(facing(normal), offset: normal * r + [0, y, 0]))
        }
        // The cap: boat-shaped along the windshaft, its back over the tail.
        out.trunk.append(.loft([[0, capBase + 0.3, 2.9], [0, capBase + 0.3, 1.2], [0, capBase + 0.3, -1.4], [0, capBase + 0.3, -3.0]],
                               radii: [[1.3, 1.1], [2.7, 2.3], [2.8, 2.4], [1.9, 1.7]], sides: 12))
        let hub = windmillHub
        out.iron.append(.tube([0, capBase + 0.9, -2.4], hub, radius: 0.42, sides: 10))
        out.iron.append(.loft([hub + [0, 0, 0.35], hub - [0, 0, 0.35]], radii: [[0.75, 0.75], [0.75, 0.75]], sides: 10))
        // The sails are their own model (`makeWindmillSails`), placed at the hub so a renderer can turn them.
        // The tail pole from the cap's back down to the stage, with its winch wheel, to turn the sails into the wind.
        let foot = SIMD3<Float>(0, stage + 1.4, 7.4)
        out.trunk.append(beam([0, capBase + 0.4, 2.6], foot, 0.36))
        out.trunk.append(beam([-1.6, capBase - 0.4, 1.8], foot + [0, 3.5, -1.2], 0.18))
        out.trunk.append(beam([1.6, capBase - 0.4, 1.8], foot + [0, 3.5, -1.2], 0.18))
        out.trunk.append(.loft([foot + [-0.08, 0, 0], foot + [0.08, 0, 0]], radii: [[1.1, 1.1], [1.1, 1.1]], sides: 12))
        return out
    }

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

    /// Turns a box's +z face to look along `normal` (horizontal).
    private static func facing(_ normal: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(simd_quatf(angle: atan2(normal.x, normal.z), axis: [0, 1, 0]))
    }
}
