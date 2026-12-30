// Ride/WorldScene.swift
// Zephyr
//
// What Zephyr World is told to draw each frame: the ride's camera, and you and the pack posed on the road, pedalling,
// leaning into bends and out of the saddle. The riders are RealityKit entities used only as a rig for their pieces'
// transforms; nothing here renders.

import Foundation
import RealityKit
import simd
import ZephyrKit

@MainActor
final class WorldScene {
    typealias CameraMode = RideCamera

    let root = Entity()
    let camera = Entity()
    static let fieldOfView: Float = 56
    let avatar: RiderAvatar
    let pack = Pack()
    /// Names and w/kg over the riders round you (Settings and the ride's controls turn them off).
    var showsNameTags = true
    /// The group as last posed, for the names Zephyr World puts over it.
    private(set) var group: GroupRide?
    var cameraMode: CameraMode {
        get { rig.mode }
        set { rig.mode = newValue }
    }
    /// The camera's field of view this frame: the roadside cameras zoom, the rider's eye sees wider.
    private(set) var fieldOfView = WorldScene.fieldOfView
    /// The rider's FTP, for telling a sprint from a hard effort; without it riders only stand on climbs.
    var ftp: Double?
    /// The hour and weather Zephyr World lights the world for.
    var atmosphere = Atmosphere.afternoon
    /// A camera placed by its owner instead of the ride's rig (the Garage's turntable), camera-to-world.
    var cameraOverride: simd_float4x4?
    /// An event's arches, lines and pen, worked out once its group is posed.
    private(set) var course: EventCourse?

    private var rig = RideCameraRig()
    /// The rider the camera follows when it isn't you, and where on the road the camera is, for the tiles round it.
    private var watched: Int?
    private(set) var focusDistance = 0.0
    /// The rider and the camera as last posed, for the gallery's stills.
    private var subject: RideCameraSubject?
    private var shot: RideCameraShot?
    private let stillEye = Entity()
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

    /// Moves everything to the rider's place on the road and the group round them; `dt` smooths the camera, which follows
    /// the bot `watching` when given (a race watched after your line). Without a group (a still) the riders stand at their
    /// starting places.
    func update(route: Route, distance: Double, cadence: Double, speed: Double, power: Double? = nil, group: GroupRide? = nil,
                watching: Int? = nil, dt: Float) {
        let group = group ?? pack.stillGroup(route: route, distance: distance)
        let here = route.position(at: distance)
        let forward = SIMD3(Float(cos(here.heading)), 0, Float(-sin(here.heading)))
        let right = SIMD3(Float(sin(here.heading)), 0, Float(cos(here.heading)))
        let placed = Self.placement(route.riderPose(at: distance, lane: group.you.lane, laneSpeed: group.you.laneSpeed, speed: speed))
        let position = placed.position, target = placed.target
        let lane = Self.across(position, from: here)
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

        var subject = RideCameraSubject(route: route, distance: distance, position: position, forward: forward, right: right,
                                        lane: lane, speed: speed, crank: crank, cadence: cadence, standing: Float(posture.standing),
                                        sprint: Float(posture.sprint), lean: Float(lean.angle), frameScale: avatar.frameScale)
        let followed = watching.flatMap { id in watchedSubject(id, route: route, group: group) }
        if watching != watched {
            watched = watching
            rig.cut()
        }
        if let followed { subject = followed }
        focusDistance = subject.distance
        let shot = rig.shot(subject, dt: dt, fieldOfView: Self.fieldOfView)
        self.subject = subject
        self.shot = shot
        fieldOfView = shot.fieldOfView
        // The rider's eye rides the bike's buzz; the others shake a little more, as a camera on a car would.
        let buzz: Float = cameraMode == .firstPerson ? 1 : 1.4
        camera.look(at: shot.look + shake * 0.6, from: shot.from + shake * buzz, upVector: shot.up, relativeTo: nil)
    }

    /// The bot `id` as the camera follows them, posed by the pack; nil when they aren't drawn.
    private func watchedSubject(_ id: Int, route: Route, group: GroupRide) -> RideCameraSubject? {
        guard let k = group.drawn.firstIndex(where: { $0.id == id }), k < pack.riders.count else { return nil }
        let bot = group.drawn[k], rider = pack.riders[k]
        let here = route.position(at: bot.distance)
        let forward = SIMD3(Float(cos(here.heading)), 0, Float(-sin(here.heading)))
        let right = SIMD3(Float(sin(here.heading)), 0, Float(cos(here.heading)))
        let position = Self.placement(route.riderPose(at: bot.distance, lane: bot.lane, laneSpeed: bot.laneSpeed, speed: bot.speed)).position
        let lane = Self.across(position, from: here)
        return RideCameraSubject(route: route, distance: bot.distance, position: position, forward: forward, right: right, lane: lane,
                                 speed: bot.speed, crank: rider.crank, cadence: bot.cadence, standing: Float(rider.posture.standing),
                                 sprint: Float(rider.posture.sprint), lean: Float(rider.lean.angle), frameScale: rider.avatar.frameScale)
    }

    /// The camera a gallery still of `moment` is taken from, as Zephyr World places it; nil before the first pose.
    func stillCamera(for moment: RideMoment) -> WorldLink.StillCamera? {
        guard let subject, let shot else { return nil }
        let focus = moment.focusX.flatMap { x in
            moment.focusY.map { y in SIMD3(Float(x), rig.height(at: SIMD3(Float(x), 0, Float(-y))), Float(-y)) }
        }
        let still = rig.stillShot(moment.kind, subject, focus: focus, current: shot)
        stillEye.look(at: still.look, from: still.from, upVector: still.up, relativeTo: nil)
        // The rider's own shot through their eye is drawn as they see it, without their head.
        let throughEye = cameraMode == .firstPerson && (moment.kind == .manual || (moment.kind == .scenic && focus == nil))
        return WorldLink.StillCamera(transform: stillEye.transformMatrix(relativeTo: nil), fieldOfView: still.fieldOfView, throughEye: throughEye)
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
        WorldLink.Frame(camera: cameraOverride ?? camera.transformMatrix(relativeTo: nil), fieldOfView: cameraOverride == nil ? fieldOfView : 30,
                        riders: riders.map(\.linkPieces),
                        standing: [Float(posture.standing)] + pack.riders.map { Float($0.posture.standing) },
                        sprint: [Float(posture.sprint)] + pack.riders.map { Float($0.posture.sprint) }, view: cameraMode)
    }

    /// A rider's place on the road in RealityKit's frame (y up, z south) and a point ahead they face.
    static func placement(_ pose: RiderPose) -> (position: SIMD3<Float>, target: SIMD3<Float>) {
        let position = SIMD3(Float(pose.x), Float(pose.elevationM) + 0.08, Float(-pose.y))
        return (position, position + SIMD3(Float(cos(pose.heading)), 0, Float(-sin(pose.heading))) * 2.5)
    }

    /// How far right of the road's middle `position` is, for the cameras that frame the rider from the road.
    static func across(_ position: SIMD3<Float>, from here: RoutePosition) -> Float {
        Float((Double(position.x) - here.x) * sin(here.heading) + (Double(-position.z) - here.y) * -cos(here.heading))
    }

    /// A vertical jitter for the surface: up to 6 mm on cobbles at 30 km/h, scaled like its road feel, from sines at
    /// 17–31 Hz that never line up into a visible rhythm.
    static func shake(_ surface: RoadSurface, speed: Double, time: Float) -> SIMD3<Float> {
        let strength = Float(RoadFeel.on(surface, speed: speed).intensity) / 55
        guard strength > 0 else { return .zero }
        let buzz = sin(time * 2 * .pi * 17) * 0.5 + sin(time * 2 * .pi * 23.7 + 1.3) * 0.3 + sin(time * 2 * .pi * 31.1 + 2.1) * 0.2
        return SIMD3(0, buzz * 0.006 * strength, 0)
    }
}
