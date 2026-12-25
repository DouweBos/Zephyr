// Ride/World/RiderLimbs.swift
// Zephyr
//
// Legs and shoes sculpted in their bones' space: each bone runs along -z from its joint. The thigh's +y is its top
// (the quads), the shin's +y its back (the calf), the shoe points down -z with its sole at -y.

import simd

nonisolated enum RiderLimbs {
    typealias Shape = SculptShape

    static func ellipsoid(_ centre: SIMD3<Float>, _ radii: SIMD3<Float>) -> Shape {
        .ellipsoid(centre, radii, simd_quatf(angle: 0, axis: [1, 0, 0]))
    }

    static let thigh: [RiderCover: WorldMesh] = {
        let length = RiderAvatar.thighLength
        var s = Sculpt<RiderCover>()
        // The bibs' leg ends a hand above the knee in a gripper band.
        let cover: (SIMD3<Float>) -> RiderCover = { p in
            p.z > -length * 0.7 ? .bibs : p.z > -length * 0.75 ? .gripper : .skin
        }
        s.add(.capsule([0, 0, 0], [0, 0, -length], 0.07, 0.046), blend: 0.04, cover)
        s.add(ellipsoid([0, 0, 0.015], [0.08, 0.075, 0.07]), blend: 0.04, cover)
        s.add(ellipsoid([0, 0.032, -0.2], [0.045, 0.04, 0.17]), blend: 0.04, cover)
        s.add(ellipsoid([0, -0.032, -0.19], [0.055, 0.045, 0.17]), blend: 0.04, cover)
        for side: Float in [-1, 1] {
            s.add(ellipsoid([side * 0.045, 0.008, -0.23], [0.04, 0.045, 0.16]), blend: 0.035, cover)
            s.add(ellipsoid([side * 0.034, 0.024, -0.38], [0.034, 0.03, 0.05]), blend: 0.025, cover)
            s.add(ellipsoid([side * 0.03, 0, -length], [0.02, 0.025, 0.026]), blend: 0.02, .skin)
        }
        s.add(ellipsoid([0, 0.04, -length], [0.026, 0.016, 0.026]), blend: 0.02, .skin)
        return s.mesh(min: [-0.12, -0.11, -length - 0.06], max: [0.12, 0.11, 0.1], cell: 0.005)
    }()

    static let shin: [RiderCover: WorldMesh] = {
        let length = RiderAvatar.shinLength
        var s = Sculpt<RiderCover>()
        // Socks to mid-calf with a stripe at the cuff.
        let cover: (SIMD3<Float>) -> RiderCover = { p in
            let cuff = -length + 0.13
            return p.z > cuff ? .skin : p.z > cuff - 0.012 ? .accent : .sock
        }
        s.add(.capsule([0, 0, 0], [0, 0, -length], 0.045, 0.029), blend: 0.03, cover)
        s.add(ellipsoid([0, -0.008, 0.0], [0.038, 0.038, 0.034]), blend: 0.03, cover)
        s.add(ellipsoid([0, 0.02, -0.22], [0.04, 0.03, 0.1]), blend: 0.03, cover)
        s.add(.capsule([0, -0.034, -0.03], [0, -0.03, -0.36], 0.015, 0.013), blend: 0.03, cover)
        s.add(.capsule([0, 0.03, -0.3], [0, 0.03, -length + 0.01], 0.014, 0.013), blend: 0.025, cover)
        for side: Float in [-1, 1] {
            s.add(ellipsoid([side * 0.022, 0.032, -0.11], [0.032, 0.035, 0.09]), blend: 0.03, cover)
            s.add(ellipsoid([side * 0.03, 0, -length + 0.02], [0.015, 0.018, 0.015]), blend: 0.015, cover)
        }
        return s.mesh(min: [-0.1, -0.1, -length - 0.05], max: [0.1, 0.1, 0.07], cell: 0.005)
    }()

    /// A road shoe: stiff sole with a cleat, a shaped upper, heel cup, a dial over the instep.
    static let shoe: [RiderCover: WorldMesh] = {
        var s = Sculpt<RiderCover>()
        let upper: (SIMD3<Float>) -> RiderCover = { $0.y < -0.022 ? .sole : .shoe }
        s.add(.box([0, -0.03, -0.06], [0.044, 0.009, 0.13], simd_quatf(angle: 0, axis: [1, 0, 0]), 0.006), blend: 0.01, .sole)
        s.add(ellipsoid([0, 0, -0.07], [0.043, 0.038, 0.12]), blend: 0.02, upper)
        s.add(ellipsoid([0, -0.006, -0.16], [0.038, 0.028, 0.05]), blend: 0.02, upper)
        s.add(ellipsoid([0, 0.006, 0.03], [0.039, 0.045, 0.045]), blend: 0.02, upper)
        s.carve(ellipsoid([0, 0.046, 0.0], [0.03, 0.02, 0.042]), blend: 0.01, .sole)
        s.add(ellipsoid([0, 0.038, -0.07], [0.016, 0.009, 0.016]), blend: 0.004, .strap)
        s.add(.box([0, -0.043, -0.08], [0.026, 0.006, 0.035], simd_quatf(angle: 0, axis: [1, 0, 0]), 0.003), blend: 0.004, .strap)
        return s.mesh(min: [-0.07, -0.065, -0.24], max: [0.07, 0.08, 0.1], cell: 0.004)
    }()
}
