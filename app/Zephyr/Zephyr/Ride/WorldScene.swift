// Ride/WorldScene.swift
// Zephyr
//
// What Zephyr World is told to draw each frame: the chase camera, and you and the pack posed on the road, pedalling,
// leaning into bends and out of the saddle. The riders are RealityKit entities used only as a rig for their pieces'
// transforms; nothing here renders.

import Foundation
import RealityKit
import simd
import ZephyrKit

@MainActor
final class WorldScene {
    enum CameraMode: CaseIterable { case chase, high, side }

    let root = Entity()
    let camera = Entity()
    static let fieldOfView: Float = 56
    let avatar: RiderAvatar
    let pack = Pack()
    /// Names and w/kg over the riders round you (Settings and the ride's controls turn them off).
    var showsNameTags = true
    /// The group as last posed, for the names Zephyr World puts over it.
    private(set) var group: GroupRide?
    var cameraMode: CameraMode = .chase
    /// The rider's FTP, for telling a sprint from a hard effort; without it riders only stand on climbs.
    var ftp: Double?
    /// The hour and weather Zephyr World lights the world for.
    var atmosphere = Atmosphere.afternoon
    /// An event's arches, lines and pen, worked out once its group is posed.
    private(set) var course: EventCourse?

    private let map = WorldMap.aeolia
    private var cameraOffset: SIMD3<Float>?
    private var crank: Float = 0
    private var shakeClock: Float = 0
    private var posture = SaddlePosture()
    private var lean = CorneringLean()

    /// `look` dresses the rider from their Garage; without one they ride in the standard kit.
    init(look: RiderLook? = nil) {
        avatar = RiderAvatar(kit: look.map(RiderAvatar.Kit.init(look:)) ?? RiderAvatar.Kit())
        root.addChild(camera)
        root.addChild(avatar.root)
        root.addChild(pack.root)
    }

    /// Moves everything to the rider's place on the road and the group round them; `dt` smooths the camera. Without a
    /// group (a still) the riders stand at their starting places.
    func update(route: Route, distance: Double, cadence: Double, speed: Double, power: Double? = nil, group: GroupRide? = nil,
                dt: Float) {
        let group = group ?? pack.stillGroup(route: route, distance: distance)
        let here = route.position(at: distance)
        let forward = SIMD3(Float(cos(here.heading)), 0, Float(-sin(here.heading)))
        let right = SIMD3(Float(sin(here.heading)), 0, Float(cos(here.heading)))
        let ahead = route.position(at: distance + 2.5)
        let lane = Float(group.you.lane - route.laneShift(at: distance))
        let aheadRight = SIMD3(Float(sin(ahead.heading)), 0, Float(cos(ahead.heading)))
        let position = SIMD3(Float(here.x), Float(here.elevationM) + 0.08, Float(-here.y)) + right * lane
        let target = SIMD3(Float(ahead.x), Float(ahead.elevationM) + 0.08, Float(-ahead.y)) + aheadRight * lane
        // Rough roads buzz the bike and the camera a few millimetres, harder the rougher and the faster.
        shakeClock += dt
        let shake = Self.shake(route.surface(at: distance), speed: speed, time: shakeClock)
        avatar.root.look(at: target + shake * 0.5, from: position + shake, relativeTo: nil)
        lean.update(speed: speed, curvature: route.curvature(at: distance), dt: Double(dt))
        avatar.lean(lean.angle)
        crank += Float(cadence / 60 * 2 * .pi) * dt
        avatar.pedal(crank: crank, speed: Float(speed), dt: dt, standing: Float(posture.standing), sprint: Float(posture.sprint))
        let grade = route.smoothedGrade(at: distance, ahead: 30)
        posture.update(grade: grade, cadence: cadence, power: power, ftp: ftp, dt: Double(dt))
        pack.update(route: route, group: group, dt: dt)
        self.group = group
        if course == nil, let run = group.run { course = EventCourse(run: run, route: route, riders: group.riders.count) }

        let up = SIMD3<Float>(0, 1, 0)
        let goal: SIMD3<Float>, look: SIMD3<Float>
        switch cameraMode {
        case .chase:
            // Close behind, just over the helmet, looking down the road past the rider's shoulder.
            goal = position - forward * 3.0 + up * 1.75 - right * 0.45
            look = position + forward * 6 + up * 0.3
        case .high:
            goal = position - forward * 16 + up * 10
            look = position + forward * 12
        case .side:
            goal = position + right * 3.6 + up * 1.2 + forward * 0.8
            look = position + up * 0.85
        }
        // Eased relative to the rider, so it swings through bends without trailing further back the faster they ride.
        let smoothing = 1 - exp(-dt * 4)
        let offset = goal - position
        let eased = cameraOffset.map { $0 + (offset - $0) * smoothing } ?? offset
        cameraOffset = eased
        var current = position + eased
        // Never under the hillside beside a climb.
        current.y = max(current.y, Float(map.height(x: Double(current.x), y: Double(-current.z))) + 0.7)
        camera.look(at: look + shake * 0.6, from: current + shake * 1.4, relativeTo: nil)
    }

    /// You first, then the pack.
    var riders: [RiderAvatar] { [avatar] + pack.riders.map(\.avatar) }

    /// The bots' names and w/kg for Zephyr World, by their place in `riders`.
    var linkTags: [WorldLink.Tag] {
        guard let group else { return [] }
        return group.drawn.enumerated().map { k, bot in WorldLink.Tag(index: k + 1, name: bot.name, wattsPerKg: bot.wattsPerKg) }
    }

    /// The camera and riders as Zephyr World draws them.
    var linkFrame: WorldLink.Frame {
        WorldLink.Frame(camera: camera.transformMatrix(relativeTo: nil), fieldOfView: Self.fieldOfView,
                        riders: riders.map(\.linkPieces),
                        standing: [Float(posture.standing)] + pack.riders.map { Float($0.posture.standing) },
                        sprint: [Float(posture.sprint)] + pack.riders.map { Float($0.posture.sprint) })
    }

    /// A vertical jitter for the surface: up to 6 mm on cobbles at 30 km/h, scaled like its road feel, from sines at
    /// 17–31 Hz that never line up into a visible rhythm.
    static func shake(_ surface: RoadSurface, speed: Double, time: Float) -> SIMD3<Float> {
        let strength = Float(RoadFeel.on(surface, speed: speed).intensity) / 55
        guard strength > 0 else { return .zero }
        let buzz = sin(time * 2 * .pi * 17) * 0.5 + sin(time * 2 * .pi * 23.7 + 1.3) * 0.3 + sin(time * 2 * .pi * 31.1 + 2.1) * 0.2
        return SIMD3(0, buzz * 0.006 * strength, 0)
    }

    func cycleCamera() {
        let all = CameraMode.allCases
        cameraMode = all[(all.firstIndex(of: cameraMode)! + 1) % all.count]
    }
}
