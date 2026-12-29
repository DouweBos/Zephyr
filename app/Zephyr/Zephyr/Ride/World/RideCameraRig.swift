// Ride/World/RideCameraRig.swift
// Zephyr
//
// Where each of the ride's cameras stands and looks: the chase, high and side views eased round the rider, the rider's
// eye bobbing with the pedal stroke, roadside cameras the rider passes one after another, and a drone circling high
// over the road. None of them goes under the ground or loses the rider behind a hillside.

import Foundation
import simd
import ZephyrKit

/// What the rider is doing this frame, for the cameras to follow.
struct RideCameraSubject {
    var route: Route
    var distance: Double
    /// Where the bike meets the road, and the road's heading there.
    var position: SIMD3<Float>
    var forward: SIMD3<Float>
    var right: SIMD3<Float>
    var lane: Float
    var speed: Double
    var crank: Float
    var cadence: Double
    var standing: Float
    var sprint: Float
    /// Radians, positive leaning left.
    var lean: Float
    var frameScale: Float = 1
}

struct RideCameraShot: Equatable {
    var from: SIMD3<Float>
    var look: SIMD3<Float>
    var up = SIMD3<Float>(0, 1, 0)
    var fieldOfView: Float
}

struct RideCameraRig {
    var mode = RideCamera.chase {
        didSet { if mode != oldValue { cut() } }
    }

    /// A roadside camera's place: how far along the ride it stands, which side and its point in the world.
    struct Spot: Equatable {
        var distance: Double
        var side: Float
        var at: SIMD3<Float>
    }

    private(set) var spot: Spot?
    private var offset: SIMD3<Float>?
    private var orbit: Float = 0.6
    private var droneLift: Float?
    private var gaze: SIMD3<Float>?
    private var zoom: Float?
    private let ground: (Double, Double) -> Double

    static let up = SIMD3<Float>(0, 1, 0)
    /// The rider's eye on the 56 cm frame (`RiderAvatar` space, forward is -z): over and just behind the head, which
    /// Zephyr World hides from this camera, so the bars and hands are in the bottom of the picture.
    static let eye = SIMD3<Float>(0, 1.68, -0.02)
    static let eyePitch: Float = 25 * .pi / 180
    static let eyeFieldOfView: Float = 80
    /// Roadside cameras stand this far ahead of the rider, the furthest the road ahead keeps them in sight; the rider
    /// passes and rides this far beyond before the next one is set up.
    static let roadsideLeads: [Double] = [60, 45, 32, 22]
    static let roadsidePassM = 14.0
    /// A drone circles this far out, a lap every two minutes, high over the ground and the trees.
    static let droneRadius: Float = 34
    static let droneLapS: Float = 120
    static let droneHeight: Float = 26
    static let droneClearance: Float = 22

    init(ground: @escaping (Double, Double) -> Double = { WorldMap.aeolia.height(x: $0, y: $1) }) {
        self.ground = ground
    }

    /// Starts the eased cameras over, so a new camera cuts straight to its place rather than drifting there.
    mutating func cut() {
        offset = nil
        spot = nil
        droneLift = nil
        gaze = nil
        zoom = nil
    }

    func height(at p: SIMD3<Float>) -> Float { Float(ground(Double(p.x), Double(-p.z))) }

    mutating func shot(_ s: RideCameraSubject, dt: Float, fieldOfView: Float) -> RideCameraShot {
        switch mode {
        case .chase, .high, .side: eased(s, dt: dt, fieldOfView: fieldOfView)
        case .firstPerson: firstPerson(s, dt: dt)
        case .roadside: roadside(s, dt: dt)
        case .drone: drone(s, dt: dt)
        }
    }

    // MARK: Chase, high and side

    private mutating func eased(_ s: RideCameraSubject, dt: Float, fieldOfView: Float) -> RideCameraShot {
        let position = s.position, forward = s.forward, right = s.right, up = Self.up
        let goal: SIMD3<Float>, look: SIMD3<Float>
        switch mode {
        case .high:
            goal = position - forward * 16 + up * 10
            look = position + forward * 12
        case .side:
            goal = position + right * 3.6 + up * 1.2 + forward * 0.8
            look = position + up * 0.85
        default:
            // Close behind, just over the helmet, looking down the road past the rider's shoulder.
            goal = position - forward * 3.0 + up * 1.75 - right * 0.45
            look = position + forward * 6 + up * 0.3
        }
        // Eased relative to the rider, so it swings through bends without trailing further back the faster they ride.
        let smoothing = 1 - exp(-dt * 4)
        let wanted = goal - position
        let eased = offset.map { $0 + (wanted - $0) * smoothing } ?? wanted
        offset = eased
        var from = position + eased
        // Never under the hillside beside a climb, nor behind it.
        from.y = max(from.y, height(at: from) + 0.7)
        from = lifted(from, toSee: position + up * 1.0)
        return RideCameraShot(from: from, look: look, fieldOfView: fieldOfView)
    }

    // MARK: The rider's eye

    private mutating func firstPerson(_ s: RideCameraSubject, dt: Float) -> RideCameraShot {
        // The head comes forward and up out of the saddle, lower and further forward sprinting.
        let standing = s.standing * (1 - s.sprint), sprint = s.standing * s.sprint
        var local = Self.eye * SIMD3(1, s.frameScale, s.frameScale)
        local += SIMD3(0, 0.05, -0.16) * standing + SIMD3(0, -0.07, -0.1) * sprint
        // Bobbing with each pedal stroke: barely seated, more and swaying side to side out of the saddle.
        let pedalling = Float(min(1, s.cadence / 40))
        local.y += sin(s.crank * 2) * (0.004 + 0.018 * s.standing) * pedalling
        local.x += sin(s.crank) * 0.035 * s.standing * pedalling
        // Leaning into a bend with the bike.
        let leanUp = Self.up * cos(s.lean) - s.right * sin(s.lean)
        let eye = s.position + s.right * local.x + leanUp * local.y - s.forward * local.z
        // Down the road the way it climbs or falls, then down to the road and the bars.
        let ahead = s.route.position(at: s.distance + 14)
        let road = SIMD3(Float(ahead.x), Float(ahead.elevationM) + 1.5, Float(-ahead.y)) + s.right * s.lane - eye
        let along = simd_normalize(road)
        let flat = simd_normalize(SIMD3(along.x, 0, along.z))
        let climb = asin(max(-0.5, min(0.5, along.y)))
        let pitch = climb - Self.eyePitch
        var look = flat * cos(pitch) + Self.up * sin(pitch)
        let smoothing = 1 - exp(-dt * 6)
        look = simd_normalize(gaze.map { $0 + (look - $0) * smoothing } ?? look)
        gaze = look
        let roll = sin(s.crank) * 0.012 * s.standing * pedalling
        let up = simd_normalize(leanUp + s.right * roll)
        return RideCameraShot(from: eye, look: eye + look * 10, up: up, fieldOfView: Self.eyeFieldOfView)
    }

    // MARK: Roadside

    private mutating func roadside(_ s: RideCameraSubject, dt: Float) -> RideCameraShot {
        let rider = s.position + Self.up * 1.0
        if spot == nil || s.distance > spot!.distance + Self.roadsidePassM || s.distance < spot!.distance - 120 {
            spot = nextSpot(s)
        }
        let at = spot!.at
        // Zoomed to keep the rider about the same size as they come in, as a television camera does.
        let range = simd_distance(at, rider)
        let wanted = max(8, min(50, 2 * atan(2.6 / max(range, 1)) * 180 / .pi))
        let fov = zoom.map { $0 + (wanted - $0) * (1 - exp(-dt * 5)) } ?? wanted
        zoom = fov
        return RideCameraShot(from: at, look: rider, fieldOfView: fov)
    }

    /// The next camera along the road: as far ahead as the rider stays in sight all the way in, on the outside of a
    /// bend or across the road from the last one, at the road's very edge (street trees, lamps, walls and the verge's
    /// shrubs all stand beyond it) at a tripod's height.
    func nextSpot(_ s: RideCameraSubject) -> Spot {
        let route = s.route
        let lastSide = spot?.side ?? -1
        for lead in Self.roadsideLeads {
            let distance = s.distance + lead
            guard route.isLoop || distance < route.lengthM - 2 else { continue }
            let curve = route.curvature(at: distance - lead / 2)
            // Outside the bend (curvature positive turns left, so the outside is right); on a straight, across the road.
            let preferred: Float = abs(curve) > 0.004 ? (curve > 0 ? 1 : -1) : -lastSide
            for side in [preferred, -preferred] {
                let at = spotPoint(route, distance, side: side)
                let approach = stride(from: s.distance, to: distance - 8, by: max(4, lead / 6)).map { d -> SIMD3<Float> in
                    let p = route.position(at: d)
                    return SIMD3(Float(p.x), Float(p.elevationM) + 1.0, Float(-p.y))
                }
                if approach.allSatisfy({ inSight(at, $0, route: route, from: s.distance, to: distance) }) {
                    return Spot(distance: distance, side: side, at: at)
                }
            }
        }
        // Nowhere along the road keeps the rider in sight long: a close camera just ahead on the verge.
        let distance = s.distance + 12
        return Spot(distance: distance, side: -lastSide, at: spotPoint(route, distance, side: -lastSide))
    }

    private func spotPoint(_ route: Route, _ distance: Double, side: Float) -> SIMD3<Float> {
        let p = route.position(at: distance)
        let right = SIMD3(Float(sin(p.heading)), 0, Float(cos(p.heading)))
        var at = SIMD3(Float(p.x), Float(p.elevationM), Float(-p.y)) + right * side * Float(route.halfWidth(at: distance) - 0.4)
        at.y = max(at.y, height(at: at)) + 1.6
        return at
    }

    /// The line from `a` to `b` stays over the ground and over the road between those distances (where there are no
    /// houses or woods), so nothing comes between the camera and the rider.
    func inSight(_ a: SIMD3<Float>, _ b: SIMD3<Float>, route: Route, from: Double, to: Double) -> Bool {
        let road = stride(from: from - 10, through: to + 10, by: 4).map { d -> SIMD2<Float> in
            let p = route.position(at: d)
            return SIMD2(Float(p.x), Float(-p.y))
        }
        let corridor = Float(route.halfWidth(at: (from + to) / 2) + 5)
        for k in 1..<10 {
            let p = a + (b - a) * (Float(k) / 10)
            if height(at: p) > p.y - 0.4 { return false }
            let flat = SIMD2(p.x, p.z)
            if road.allSatisfy({ simd_distance($0, flat) > corridor }) { return false }
        }
        return true
    }

    // MARK: Drone

    private mutating func drone(_ s: RideCameraSubject, dt: Float) -> RideCameraShot {
        orbit += dt * 2 * .pi / Self.droneLapS
        let rider = s.position + Self.up * 1.0
        let around = SIMD3(cos(orbit), 0, sin(orbit)) * Self.droneRadius
        var from = s.position + around
        // High over the ground under it and clear of the hillside between it and the rider.
        var lift = max(Self.droneHeight, height(at: from) - s.position.y + Self.droneClearance)
        while lift < 90, !clear(s.position + around + Self.up * lift, rider) { lift += 6 }
        let eased = droneLift.map { $0 + (lift - $0) * (1 - exp(-dt * 1.5)) } ?? lift
        droneLift = eased
        from.y = s.position.y + max(eased, height(at: from) - s.position.y + Self.droneClearance * 0.6)
        return RideCameraShot(from: from, look: rider, fieldOfView: 50)
    }

    /// The ground stays below the line from `a` to `b`.
    func clear(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool {
        (1..<12).allSatisfy { k in
            let p = a + (b - a) * (Float(k) / 12)
            return height(at: p) < p.y - 0.5
        }
    }

    /// Raised until the hillside no longer stands between the camera and the rider.
    private func lifted(_ from: SIMD3<Float>, toSee target: SIMD3<Float>) -> SIMD3<Float> {
        var from = from
        for _ in 0..<8 where !clear(from, target) { from.y += 1 }
        return from
    }
}
