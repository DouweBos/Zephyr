// Ride/World/RiderPose.swift
// Zephyr
//
// Moves a Zephyr World body's skeleton each frame from the riding pose it was baked in, as world/scripts/rider_pose.gd
// does: legs to the app's pedals, hips rocking with the stroke, and out of the saddle the bike swinging under the rider,
// the hips forward over the cranks, the head level; sprinting, hips up, back flat and hands in the drops.

import RealityKit
import simd

@MainActor
struct RiderPose {
    // The bike and the body's baked pose, as rider_pose.gd has them.
    static let standShift = SIMD3<Float>(0, 0.09, -0.2)
    static let standPitch: Float = -4 * .pi / 180
    static let sprintForward: Float = 0.12
    static let sprintLeg: Float = 0.995
    static let sprintBack: Float = 8 * .pi / 180
    static let sprintReach: Float = 0.82
    static let sprintElbows: Float = 0.6
    static let rock: Float = 8 * .pi / 180
    static let sprintRock: Float = 15 * .pi / 180
    static let follow: Float = 0.25
    static let hoodTop = SIMD3<Float>(0.21, 0.905, -0.462)
    static let hook = SIMD3<Float>(0.21, 0.75, -0.43)
    static let forearmRoll: Float = 0.6
    static let sway: Float = 1.5 * .pi / 180
    static let bones = ["pelvis", "head", "thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r",
                        "upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r"]

    /// Where the app's leg pieces put a hip, knee and ankle, and which way the shoe's toe points.
    struct Leg {
        var hip, knee, ankle, toe: SIMD3<Float>
    }

    let model: ModelEntity
    /// The skeleton's root joint's parent: the model's transform in the rider's space.
    private let base: simd_float4x4
    private let parents: [Int]
    private let restLocal: [simd_float4x4]
    private var local: [simd_float4x4]
    private let index: [String: Int]
    private var rest: [String: simd_float4x4] = [:]
    private var lengths: [String: Float] = [:]
    private var drops: [String: simd_float4x4] = [:]
    private var sprintShift = SIMD3<Float>.zero
    private var sprintPitch: Float = 0
    private let bottomBracket: SIMD3<Float>
    private let ankle: SIMD3<Float>

    /// `size` is the frame scale the body was baked on; `base` places the model in the rider's space.
    init?(model: ModelEntity, base: simd_float4x4, size: Float) {
        let names = model.jointNames
        guard !names.isEmpty else { return nil }
        self.model = model
        self.base = base
        var index: [String: Int] = [:]
        for (i, path) in names.enumerated() { index[String(path.split(separator: "/").last ?? "")] = i }
        parents = names.map { path in
            let up = path.split(separator: "/").dropLast().joined(separator: "/")
            return names.firstIndex(of: up) ?? -1
        }
        restLocal = model.jointTransforms.map(\.matrix)
        local = restLocal
        self.index = index
        guard Self.bones.allSatisfy({ index[$0] != nil }) else { return nil }
        bottomBracket = RiderAvatar.sizePivot + (RiderAvatar.bottomBracket - RiderAvatar.sizePivot) * size
        ankle = SIMD3(0, 0.07, 0.04) * size
        for bone in Self.bones { rest[bone] = global(index[bone]!) }
        for (a, b, c) in [("thigh", "calf", "foot"), ("upperarm", "lowerarm", "hand")] {
            for side in ["l", "r"] {
                lengths[a + "_" + side] = simd_distance(origin(a + "_" + side), origin(b + "_" + side))
                lengths[b + "_" + side] = simd_distance(origin(b + "_" + side), origin(c + "_" + side))
            }
        }
        for side in ["l", "r"] {
            let sign: Float = side == "l" ? -1 : 1
            let hood = Self.hood(sign), hook = Self.hook(sign)
            let r = rest["hand_" + side]!
            let turn = hook.basis * hood.basis.inverse
            drops[side] = Self.transform(turn * Self.basis(r), Self.position(r) + (hook.at - hood.at) * size)
        }
        solveSprint(size: size)
    }

    private func origin(_ bone: String) -> SIMD3<Float> { Self.position(rest[bone]!) }

    /// Where a bone is now, in the rider's space.
    func position(of bone: String) -> SIMD3<Float> { Self.position(global(bone)) }

    /// Where a hand grips in the drops, in the rider's space.
    func drop(_ side: String) -> SIMD3<Float> { Self.position(drops[side]!) }

    // MARK: Skeleton space

    private func global(_ i: Int) -> simd_float4x4 {
        (parents[i] < 0 ? base : global(parents[i])) * local[i]
    }

    private func global(_ bone: String) -> simd_float4x4 { global(index[bone]!) }

    private mutating func setGlobal(_ bone: String, _ m: simd_float4x4) {
        let i = index[bone]!
        local[i] = (parents[i] < 0 ? base : global(parents[i])).inverse * m
    }

    // MARK: Each frame

    /// The legs' hip, knee, ankle and toe direction come from the app's pieces in the bike's space (the body swings
    /// with the bike by `roll`, from `roll(crank:standing:sprint:)`), right leg first.
    mutating func pose(crank: Float, standing: Float, sprint: Float, roll: Float,
                       legs: [Leg]) {
        local = restLocal
        let s = Self.smooth(standing), k = Self.smooth(sprint)
        let pivot = (origin("thigh_l") + origin("thigh_r")) / 2
        var hips = Self.translation(pivot) * Self.rotation(.init(1, 0, 0), Self.mix(Self.standPitch, sprintPitch, k) * s)
            * Self.translation(-pivot) * rest["pelvis"]!
        hips.columns.3 += SIMD4(Self.mix(Self.standShift, sprintShift, k) * s, 0)
        let lean = -roll * (1 - Self.follow) - sin(crank) * Self.sway * (1 - s)
        hips = Self.rotation(.init(0, 0, 1), lean) * hips
        setGlobal("pelvis", hips)
        // The head keeps its line on the road whatever the bike and hips do.
        let head = global("head")
        setGlobal("head", Self.transform(Self.basis(Self.rotation(.init(0, 0, 1), -roll)) * Self.basis(rest["head"]!), Self.position(head)))
        for side in ["l", "r"] { arm(side, low: k * s) }
        for (leg, side) in ["r", "l"].enumerated() where leg < legs.count { self.leg(side, legs[leg]) }
        model.jointTransforms = local.map { Transform(matrix: $0) }
    }

    /// How far the bike swings under the rider this frame, away from the pedal being pushed.
    static func roll(crank: Float, standing: Float, sprint: Float) -> Float {
        -sin(crank) * mix(rock, sprintRock, smooth(sprint)) * smooth(standing)
    }

    private mutating func arm(_ side: String, low: Float) {
        let shoulder = Self.position(global("upperarm_" + side))
        var hand = rest["hand_" + side]!
        if low > 0 { hand = Self.interpolate(hand, drops[side]!, low) }
        let mid = (origin("upperarm_" + side) + Self.position(hand)) / 2
        let out = SIMD3<Float>(Self.sprintElbows * low * (side == "l" ? -1 : 1), 0, 0)
        let elbow = Self.twoBone(shoulder, Self.position(hand), lengths["upperarm_" + side]!, lengths["lowerarm_" + side]!,
                                 bend: origin("lowerarm_" + side) - mid + out)
        aim("upperarm_" + side, "lowerarm_" + side, shoulder, elbow)
        aim("lowerarm_" + side, "hand_" + side, elbow, Self.position(hand))
        if low > 0 { rollForearm(side, hand: Self.basis(hand)) }
        setGlobal("hand_" + side, hand)
    }

    /// Turns the forearm about itself by part of the hand's roll beyond its baked one, so the wrist doesn't twist.
    private mutating func rollForearm(_ side: String, hand: simd_float3x3) {
        let fore = global("lowerarm_" + side)
        let now = simd_quatf(Self.orthonormal(Self.basis(fore)).inverse * Self.orthonormal(hand))
        let was = simd_quatf(Self.orthonormal(Self.basis(rest["lowerarm_" + side]!)).inverse
            * Self.orthonormal(Self.basis(rest["hand_" + side]!)))
        var twist = 2 * (atan2(now.imag.y, now.real) - atan2(was.imag.y, was.real))
        twist = remainder(twist, 2 * .pi)
        setGlobal("lowerarm_" + side, Self.transform(Self.basis(fore) * Self.basis(Self.rotation(.init(0, 1, 0), twist * Self.forearmRoll)),
                                                    Self.position(fore)))
    }

    private mutating func leg(_ side: String, _ app: Leg) {
        let hip = Self.position(global("thigh_" + side))
        let knee = Self.twoBone(hip, app.ankle, lengths["thigh_" + side]!, lengths["calf_" + side]!, bend: app.knee - app.hip)
        aim("thigh_" + side, "calf_" + side, hip, knee)
        aim("calf_" + side, "foot_" + side, knee, app.ankle)
        aim("foot_" + side, "ball_" + side, app.ankle, app.ankle + app.toe)
    }

    private mutating func aim(_ bone: String, _ child: String, _ from: SIMD3<Float>, _ to: SIMD3<Float>) {
        let r = rest[bone]!
        let was = simd_normalize(origin(child) - Self.position(r))
        let turn = simd_quatf(from: was, to: simd_normalize(to - from))
        setGlobal(bone, Self.transform(simd_float3x3(turn) * Self.basis(r), from))
    }

    /// The sprint for this body: hips up as far as the legs reach the bottom of the stroke, the back pitched flat as
    /// far as the arms still reach the drops with their elbows bent.
    private mutating func solveSprint(size: Float) {
        let pivot = (origin("thigh_l") + origin("thigh_r")) / 2
        let centre = bottomBracket + ankle
        let leg = min(lengths["thigh_l"]! + lengths["calf_l"]!, lengths["thigh_r"]! + lengths["calf_r"]!)
        let dz = pivot.z - Self.sprintForward * size - centre.z
        let reach = Self.sprintLeg * leg - RiderAvatar.crankLength * size
        let rise = centre.y + sqrt(max(0, reach * reach - dz * dz)) - pivot.y
        sprintShift = SIMD3(0, min(max(rise, 0.03), 0.15), -Self.sprintForward * size)
        let arm = lengths["upperarm_l"]! + lengths["lowerarm_l"]!
        let shoulder = origin("upperarm_l")
        for deg in 0...45 {
            let p = -Float(deg) * .pi / 180
            let back = Self.basis(Self.rotation(.init(1, 0, 0), p)) * (shoulder - pivot)
            sprintPitch = p
            if atan2(back.y, -back.z) <= Self.sprintBack,
               simd_distance(pivot + sprintShift + back, Self.position(drops["l"]!)) <= Self.sprintReach * arm { break }
        }
    }
}

// MARK: - Geometry

extension RiderPose {
    /// A hand's frame and wrist on the 56 cm frame's hood, as make_rider.py baked it (palm down and in on its top).
    static func hood(_ sign: Float) -> (at: SIMD3<Float>, basis: simd_float3x3) {
        let along = simd_normalize(SIMD3<Float>(sign * 0.12, -0.22, -1))
        let angle: Float = 35 * .pi / 180
        let f = frame(along, SIMD3(-sign * cos(angle), sin(angle), 0))
        var palm = f.columns.2 * sign
        if palm.y > 0 { palm = -palm }
        return (SIMD3(sign * hoodTop.x, hoodTop.y, hoodTop.z) - palm * 0.02 - along * 0.05, f)
    }

    /// In the drop's hook: the hand pointing down and in round the bar, index finger forward along it to the lever.
    static func hook(_ sign: Float) -> (at: SIMD3<Float>, basis: simd_float3x3) {
        let f = frame(SIMD3(-sign * 0.3, -0.92, -0.4), simd_normalize(SIMD3<Float>(0, 0.4, -0.92)))
        let palm = -f.columns.2 * sign
        return (SIMD3(sign * hook.x, hook.y, hook.z) - f.columns.0 * 0.065 - palm * 0.025, f)
    }

    static func frame(_ along: SIMD3<Float>, _ across: SIMD3<Float>) -> simd_float3x3 {
        let x = simd_normalize(along)
        let y = simd_normalize(across - x * simd_dot(across, x))
        return simd_float3x3(x, y, simd_cross(x, y))
    }

    static func twoBone(_ start: SIMD3<Float>, _ end: SIMD3<Float>, _ a: Float, _ b: Float, bend: SIMD3<Float>) -> SIMD3<Float> {
        let d = min(simd_distance(start, end), a + b - 0.002)
        let along = simd_normalize(end - start)
        let side = simd_normalize(bend - along * simd_dot(bend, along))
        let x = (a * a - b * b + d * d) / (2 * d)
        return start + along * x + side * sqrt(max(0, a * a - x * x))
    }

    static func smooth(_ t: Float) -> Float {
        let x = min(max(t, 0), 1)
        return x * x * (3 - 2 * x)
    }

    static func mix<T: SIMD>(_ a: T, _ b: T, _ t: T.Scalar) -> T where T.Scalar: FloatingPoint { a + (b - a) * t }
    static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

    static func position(_ m: simd_float4x4) -> SIMD3<Float> { SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z) }

    static func basis(_ m: simd_float4x4) -> simd_float3x3 {
        simd_float3x3(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z), SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z),
                      SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
    }

    static func orthonormal(_ b: simd_float3x3) -> simd_float3x3 {
        let x = simd_normalize(b.columns.0)
        let y = simd_normalize(b.columns.1 - x * simd_dot(b.columns.1, x))
        return simd_float3x3(x, y, simd_cross(x, y))
    }

    static func transform(_ b: simd_float3x3, _ origin: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(SIMD4(b.columns.0, 0), SIMD4(b.columns.1, 0), SIMD4(b.columns.2, 0), SIMD4(origin, 1))
    }

    static func translation(_ v: SIMD3<Float>) -> simd_float4x4 { transform(matrix_identity_float3x3, v) }

    static func rotation(_ axis: SIMD3<Float>, _ angle: Float) -> simd_float4x4 {
        transform(simd_float3x3(simd_quatf(angle: angle, axis: axis)), .zero)
    }

    /// Origins mixed and rotations slerped, as Godot's interpolate_with.
    static func interpolate(_ a: simd_float4x4, _ b: simd_float4x4, _ t: Float) -> simd_float4x4 {
        let qa = simd_quatf(orthonormal(basis(a))), qb = simd_quatf(orthonormal(basis(b)))
        let scale = SIMD3(simd_length(basis(a).columns.0), simd_length(basis(a).columns.1), simd_length(basis(a).columns.2))
        let r = simd_float3x3(simd_slerp(qa, qb, t)) * simd_float3x3(diagonal: scale)
        return transform(r, mix(position(a), position(b), t))
    }
}
