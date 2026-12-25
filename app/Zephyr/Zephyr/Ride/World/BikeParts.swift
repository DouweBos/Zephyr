// Ride/World/BikeParts.swift
// Zephyr
//
// The bike's smaller parts, which the chase camera sees from behind: drivetrain, disc brakes and a bottle.
// Drive side is +x; wheel parts are in the wheel's space, centred on its axle.

import simd

extension RiderAvatar {
    /// Eleven cogs stacked on the rear hub, smallest outboard, turning with the wheel.
    nonisolated static func cassette() -> WorldMesh {
        var mesh = WorldMesh()
        for k in 0..<11 {
            let radius: Float = 0.024 + Float(10 - k) * 0.0028
            mesh.append(.ellipsoid([0.022 + Float(k) * 0.0036, 0, 0], radii: [0.0012, radius, radius], rings: 4, segments: 28))
        }
        return mesh
    }

    /// A brake rotor on the non-drive side, with its spider to the hub.
    nonisolated static func rotor() -> WorldMesh {
        var mesh = WorldMesh.torus(major: 0.068, minor: 0.006, segments: 36, sides: 4)
            .transformed(simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 1, 0])), offset: [-0.045, 0, 0])
        for k in 0..<6 {
            let a = Float(k) / 6 * 2 * .pi
            mesh.append(.tube([-0.045, 0, 0], [-0.045, sin(a) * 0.064, cos(a) * 0.064], radius: 0.0035, sides: 4))
        }
        return mesh
    }

    /// Chain runs, the rear derailleur with its pulleys, and the brake calipers: fixed to the frame.
    nonisolated static func drivetrain() -> WorldMesh {
        var mesh = WorldMesh()
        let x: Float = 0.046
        let ringTop = bottomBracket + SIMD3(x, 0.095, 0), ringBottom = bottomBracket + SIMD3(x, -0.095, 0)
        let cogTop = rearAxle + SIMD3(x, 0.05, 0)
        let upperPulley = rearAxle + SIMD3(x + 0.008, -0.045, 0.006), lowerPulley = rearAxle + SIMD3(x + 0.008, -0.095, -0.02)
        mesh.append(.loft([ringTop, cogTop], radii: [[0.004, 0.006], [0.004, 0.006]], sides: 4))
        mesh.append(.loft([ringBottom, lowerPulley + SIMD3(0, -0.012, 0)], radii: [[0.004, 0.006], [0.004, 0.006]], sides: 4))
        for pulley in [upperPulley, lowerPulley] {
            mesh.append(.ellipsoid(pulley, radii: [0.005, 0.014, 0.014], rings: 4, segments: 12))
        }
        mesh.append(.box((upperPulley + lowerPulley) / 2 + SIMD3(0.007, 0, 0), size: [0.004, 0.075, 0.03]))
        mesh.append(.box(rearAxle + SIMD3(x + 0.012, -0.012, 0.01), size: [0.014, 0.04, 0.03]))
        // Flat-mount calipers over the rotors.
        mesh.append(.box(rearAxle + SIMD3(-0.05, 0.045, -0.045), size: [0.02, 0.028, 0.05]))
        mesh.append(.box(frontAxle + SIMD3(-0.05, 0.045, 0.045), size: [0.02, 0.028, 0.05]))
        return mesh
    }

    /// A bottle in its cage on the down tube.
    nonisolated static func bottle() -> WorldMesh {
        let tube = simd_normalize(headBottom - bottomBracket), up = simd_normalize(SIMD3(0, tube.z, -tube.y) * -1)
        let base = bottomBracket + (headBottom - bottomBracket) * 0.28 + up * 0.05
        let top = base + tube * 0.19
        var mesh = WorldMesh.loft([base, base + tube * 0.01, top - tube * 0.03, top], radii: [[0.03, 0.03], [0.035, 0.035],
                                                                                              [0.035, 0.035], [0.022, 0.022]])
        mesh.append(.tube(top, top + tube * 0.025, radius: 0.012, sides: 8))
        return mesh
    }
}
