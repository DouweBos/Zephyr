// Ride/World/RiderBody.swift
// Zephyr
//
// The rider's body sculpted as distance fields: torso and arms at 6 mm, head, hands and helmet at 3.5 mm, each split by
// what covers it. Everything is in the avatar's space (-z forward, +y up), on the hoods in a racing position.

import simd

/// What covers each part of a rider, one material each.
nonisolated enum RiderCover: Int, CaseIterable, Sendable {
    case jersey, accent, gripper, bibs, skin, hair, glove, sock, shoe, sole, helmet, vent, strap
}

nonisolated enum RiderBody {
    typealias Shape = SculptShape

    /// Meshes per cover, built once and shared by every rider.
    static let meshes: [RiderCover: WorldMesh] = {
        var out: [RiderCover: WorldMesh] = [:]
        for part in [torso(), head(), hands(), helmet()] {
            for (cover, mesh) in part { out[cover, default: WorldMesh()].append(mesh) }
        }
        return out
    }()

    static func turn(_ along: SIMD3<Float>) -> simd_quatf { simd_quatf(from: [0, 0, -1], to: simd_normalize(along)) }

    static func ellipsoid(_ centre: SIMD3<Float>, _ radii: SIMD3<Float>, along: SIMD3<Float> = [0, 0, -1]) -> Shape {
        .ellipsoid(centre, radii, turn(along))
    }

    // MARK: Torso and arms

    static let pelvis = RiderAvatar.hip + SIMD3(0, 0.03, 0)
    static let spine = simd_normalize(RiderAvatar.shoulder - pelvis)
    static let spineLength = simd_length(RiderAvatar.shoulder - pelvis)
    /// Out of the rider's back, square to the spine.
    static let back = SIMD3<Float>(0, -spine.z, spine.y)

    /// A point `f` of the way up the spine, `x` to the side and `out` off the back.
    static func onSpine(_ f: Float, _ x: Float = 0, _ out: Float = 0) -> SIMD3<Float> {
        pelvis + spine * spineLength * f + SIMD3(x, 0, 0) + back * out
    }

    /// Jersey panels by position: a band across the back, the pockets' hem, a collar and the zip.
    static func torsoCover(_ p: SIMD3<Float>) -> RiderCover {
        if p.y < RiderAvatar.hip.y + 0.06 { return .bibs }
        let f = simd_dot(p - pelvis, spine) / spineLength, out = simd_dot(p - pelvis, back)
        if f > 1.03 { return .accent }
        if abs(p.x) < 0.006, out < -0.04 { return .strap }
        if out > 0.02, (0.55...0.61).contains(f) || (0.255...0.272).contains(f) { return .accent }
        return .jersey
    }

    static func torso() -> [RiderCover: WorldMesh] {
        var s = Sculpt<RiderCover>()
        let along = spine
        s.add(ellipsoid(onSpine(0), [0.165, 0.12, 0.13], along: along), blend: 0.05, torsoCover)
        s.add(ellipsoid(onSpine(0.38), [0.15, 0.1, 0.19], along: along), blend: 0.05, torsoCover)
        s.add(ellipsoid(onSpine(0.7, 0, -0.01), [0.185, 0.112, 0.17], along: along), blend: 0.05, torsoCover)
        s.add(ellipsoid(RiderAvatar.shoulder + SIMD3(0, 0, 0.02), [0.2, 0.072, 0.08], along: along), blend: 0.05, torsoCover)
        // Rear pockets, loaded a little, below the band.
        s.add(ellipsoid(onSpine(0.15, 0, 0.082), [0.14, 0.018, 0.07], along: along), blend: 0.05, torsoCover)
        for side: Float in [-1, 1] {
            s.add(ellipsoid(onSpine(-0.02, side * 0.075, 0.03), [0.09, 0.085, 0.1], along: along), blend: 0.04, .bibs)
            s.add(ellipsoid(onSpine(0.55, side * 0.105), [0.075, 0.07, 0.17], along: along), blend: 0.04, torsoCover)
            s.add(ellipsoid(onSpine(0.84, side * 0.085, 0.07), [0.07, 0.03, 0.08], along: along), blend: 0.04, torsoCover)
            s.add(ellipsoid(onSpine(0.97, side * 0.07, 0.06), [0.07, 0.035, 0.06], along: along), blend: 0.04, torsoCover)
            arm(&s, side: side)
        }
        // The spine's groove shows through the lycra.
        s.carve(.capsule(onSpine(0.22, 0, 0.112), onSpine(0.86, 0, 0.105), 0.012, 0.01), blend: 0.03, .jersey)
        s.add(.capsule(RiderAvatar.shoulder + SIMD3(0, 0.03, -0.04), RiderAvatar.headCenter + SIMD3(0, -0.05, 0.035), 0.05, 0.043),
              blend: 0.04, .skin)
        return s.mesh(min: [-0.36, 0.82, -0.62], max: [0.36, 1.44, 0.46], cell: 0.006)
    }

    static let hoods = RiderAvatar.headTop + SIMD3(0, 0.03, -0.17)

    static func arm(_ s: inout Sculpt<RiderCover>, side: Float) {
        let shoulder = RiderAvatar.shoulder + SIMD3(side * 0.19, -0.02, 0.02)
        let hand = hoods + SIMD3(side * (RiderAvatar.hoodX - 0.005), 0, 0)
        let elbow = shoulder + (hand - shoulder) * 0.5 + SIMD3(side * 0.04, -0.03, 0.075)
        let wrist = hand + (elbow - hand) * 0.14
        let upper = elbow - shoulder, fore = wrist - elbow
        // Short sleeves end in a gripper band two-thirds of the way to the elbow.
        let sleeve: (SIMD3<Float>) -> RiderCover = { p in
            let t = simd_dot(p - shoulder, upper) / simd_dot(upper, upper)
            return t < 0.56 ? .jersey : t < 0.62 ? .gripper : .skin
        }
        s.add(ellipsoid(shoulder, [0.072, 0.068, 0.075]), blend: 0.04, .jersey)
        s.add(.capsule(shoulder, elbow, 0.054, 0.039), blend: 0.03, sleeve)
        s.add(ellipsoid(shoulder + upper * 0.55 + SIMD3(0, -0.016, 0), [0.034, 0.03, 0.07], along: upper), blend: 0.03, sleeve)
        s.add(ellipsoid(shoulder + upper * 0.5 + SIMD3(0, 0.02, 0.01), [0.038, 0.032, 0.085], along: upper), blend: 0.03, sleeve)
        s.add(ellipsoid(elbow + SIMD3(0, 0.005, 0.012), [0.03, 0.03, 0.03]), blend: 0.02, .skin)
        s.add(.capsule(elbow, wrist, 0.039, 0.024), blend: 0.025, .skin)
        s.add(ellipsoid(elbow + fore * 0.28 + SIMD3(side * 0.008, 0.006, 0), [0.038, 0.033, 0.075], along: fore), blend: 0.03, .skin)
    }

    // MARK: Hands, head and helmet

    /// Gloved hands on the hoods, fingers wrapped round the lever, short fingers bare.
    static func hands() -> [RiderCover: WorldMesh] {
        var s = Sculpt<RiderCover>()
        // The palm rests on top of the hood.
        let p = hoods + SIMD3<Float>(0, 0.025, 0.012)
        for side: Float in [-1, 1] {
            let x = side * (RiderAvatar.hoodX - 0.005)
            let palm = SIMD3<Float>(x, p.y, p.z)
            s.add(ellipsoid(palm, [0.038, 0.02, 0.048]), blend: 0.012, .glove)
            s.add(.capsule(palm + SIMD3(0, 0.006, 0.05), palm + SIMD3(0, 0.002, 0.01), 0.026, 0.03), blend: 0.015, .glove)
            for i in 0..<4 {
                let z = p.z - 0.018 - Float(i) * 0.0155, r: Float = i == 3 ? 0.0075 : 0.0088
                let knuckle = SIMD3<Float>(x - side * 0.022, p.y + 0.003, z), middle = SIMD3<Float>(x - side * 0.04, p.y - 0.02, z - 0.003)
                let tip = SIMD3<Float>(x - side * 0.03, p.y - 0.045, z - 0.004)
                s.add(.capsule(knuckle, middle, r, r * 0.95), blend: 0.006) { $0.y > p.y - 0.015 ? .glove : .skin }
                s.add(.capsule(middle, tip, r * 0.95, r * 0.85), blend: 0.005, .skin)
            }
            s.add(.capsule(palm + SIMD3(side * 0.03, -0.004, 0.02), SIMD3(x + side * 0.032, p.y - 0.03, p.z - 0.022), 0.011, 0.009),
                  blend: 0.01, .skin)
        }
        return s.mesh(min: [-0.27, p.y - 0.075, p.z - 0.092], max: [0.27, p.y + 0.035, p.z + 0.068], cell: 0.0035)
    }

    static let face: SIMD3<Float> = simd_normalize([0, -0.25, -1])
    static let headUp = simd_normalize(SIMD3<Float>(0, 1, 0) - face * face.y)

    /// A point on the head: `f` toward the face, `u` up it, `x` to the side.
    static func onHead(_ f: Float, _ u: Float, _ x: Float = 0) -> SIMD3<Float> {
        RiderAvatar.headCenter + face * f + headUp * u + SIMD3(x, 0, 0)
    }

    static func head() -> [RiderCover: WorldMesh] {
        var s = Sculpt<RiderCover>()
        let hairline: (SIMD3<Float>) -> RiderCover = { p in
            let q = p - RiderAvatar.headCenter
            return simd_dot(q, face) < 0.025 && simd_dot(q, headUp) > -0.075 ? .hair : .skin
        }
        s.add(ellipsoid(onHead(0.005, 0.015), [0.075, 0.092, 0.097], along: face), blend: 0.02, hairline)
        s.add(ellipsoid(onHead(-0.05, -0.02), [0.068, 0.06, 0.055], along: face), blend: 0.015, .hair)
        s.add(ellipsoid(onHead(0.083, 0.036), [0.058, 0.014, 0.02], along: face), blend: 0.02, .skin)
        s.add(ellipsoid(onHead(0.045, -0.055), [0.056, 0.04, 0.055], along: face), blend: 0.03, .skin)
        s.add(ellipsoid(onHead(0.088, -0.082), [0.022, 0.02, 0.018], along: face), blend: 0.02, .skin)
        s.add(.capsule(onHead(0.088, 0.02), onHead(0.106, -0.014), 0.007, 0.011), blend: 0.012, .skin)
        s.add(ellipsoid(onHead(0.106, -0.018), [0.013, 0.011, 0.012], along: face), blend: 0.01, .skin)
        s.add(ellipsoid(onHead(0.095, -0.046), [0.02, 0.006, 0.008], along: face), blend: 0.008, .skin)
        s.add(ellipsoid(onHead(0.093, -0.057), [0.018, 0.007, 0.008], along: face), blend: 0.008, .skin)
        for side: Float in [-1, 1] {
            s.add(ellipsoid(onHead(0.068, -0.01, side * 0.04), [0.022, 0.015, 0.02], along: face), blend: 0.02, .skin)
            s.add(ellipsoid(onHead(0.098, -0.022, side * 0.012), [0.008, 0.007, 0.008], along: face), blend: 0.008, .skin)
            s.add(ellipsoid(onHead(-0.004, 0, side * 0.075), [0.01, 0.03, 0.02], along: face), blend: 0.008, .skin)
            s.carve(ellipsoid(onHead(0, 0, side * 0.084), [0.006, 0.014, 0.01], along: face), blend: 0.005, .skin)
        }
        s.add(.capsule(RiderAvatar.shoulder + SIMD3(0, 0.03, -0.04), RiderAvatar.headCenter + SIMD3(0, -0.05, 0.035), 0.05, 0.043),
              blend: 0.03, .skin)
        let c = RiderAvatar.headCenter
        return s.mesh(min: SIMD3(-0.12, 1.38, c.z - 0.15), max: SIMD3(0.12, c.y + 0.13, c.z + 0.15), cell: 0.0035)
    }

    /// A road helmet: a shell with a tail, hollowed to fit, open underneath, vents carved through, straps to the chin.
    static func helmet() -> [RiderCover: WorldMesh] {
        var s = Sculpt<RiderCover>()
        let centre = onHead(-0.02, 0.045)
        let radii = SIMD3<Float>(0.108, 0.094, 0.156)
        s.add(.ellipsoid(centre, radii, turn(face)), blend: 0.04, .helmet)
        s.add(ellipsoid(centre - face * 0.1 - headUp * 0.015, [0.075, 0.05, 0.075], along: face), blend: 0.05, .helmet)
        s.carve(.ellipsoid(centre - headUp * 0.012, radii - 0.02, turn(face)), blend: 0, .vent)
        s.carve(.box(centre - headUp * 0.098, [0.2, 0.055, 0.25], turn(face), 0.004), blend: 0.008, .vent)
        for x: Float in [-0.064, -0.032, 0, 0.032, 0.064] {
            let top = radii.y * (1 - pow(x / radii.x, 2)).squareRoot() * 0.97
            for (front, rear) in [(Float(0.095), Float(0.025)), (Float(-0.01), Float(-0.085))] {
                let a = centre + SIMD3(x, 0, 0) + headUp * top + face * front, b = centre + SIMD3(x, 0, 0) + headUp * top + face * rear
                s.carve(.capsule(a, b, 0.009, 0.009), blend: 0.006, .vent)
            }
        }
        for side: Float in [-1, 1] {
            let chin = onHead(0.05, -0.1, side * 0.02)
            s.add(.capsule(onHead(0.025, -0.005, side * 0.078), chin, 0.0045, 0.0045), blend: 0, .strap)
            s.add(.capsule(onHead(-0.035, -0.005, side * 0.074), onHead(0.02, -0.06, side * 0.066), 0.0045, 0.0045), blend: 0, .strap)
        }
        let c = RiderAvatar.headCenter
        return s.mesh(min: SIMD3(-0.13, c.y - 0.13, c.z - 0.22), max: SIMD3(0.13, c.y + 0.16, c.z + 0.2), cell: 0.0035)
    }
}
