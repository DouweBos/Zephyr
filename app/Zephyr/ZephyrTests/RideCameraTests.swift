import Foundation
import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The ride's cameras in Zephyr World: the rider's eye at the head looking down the road to the bars, roadside cameras
/// set up ahead and leapfrogging once passed, a drone high over the road, and none under the ground or behind a hill.
@MainActor
@Suite(.serialized)
struct RideCameraTests {
    private func eye(_ scene: WorldScene) -> SIMD3<Float> { scene.camera.position(relativeTo: nil) }
    private func looking(_ scene: WorldScene) -> SIMD3<Float> { -scene.camera.transformMatrix(relativeTo: nil).columns.2.xyz }
    private func ground(_ p: SIMD3<Float>) -> Float { Float(WorldMap.aeolia.height(x: Double(p.x), y: Double(-p.z))) }
    private func road(_ route: Route, _ distance: Double) -> SIMD3<Float> {
        let p = route.position(at: distance)
        return SIMD3(Float(p.x), Float(p.elevationM), Float(-p.y))
    }

    @Test func theRidersEyeLooksDownTheRoadFromTheHead() throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let scene = WorldScene()
        scene.cameraMode = .firstPerson
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1)
        let at = eye(scene), here = road(route, 3000), bike = scene.avatar.root.position(relativeTo: nil)
        #expect(at.y - here.y > 1.5 && at.y - here.y < 1.85, "at the head")
        #expect(simd_distance(SIMD2(at.x, at.z), SIMD2(bike.x, bike.z)) < 0.5, "over the bike")
        let ahead = simd_normalize(road(route, 3020) - here)
        let look = looking(scene)
        #expect(simd_dot(SIMD2(look.x, look.z), SIMD2(ahead.x, ahead.z)) > 0.8, "down the road")
        #expect(look.y < -0.3 && look.y > -0.5, "tipped down to the road and the bars")
        #expect(scene.linkFrame.view == .firstPerson && scene.linkFrame.fieldOfView == RideCameraRig.eyeFieldOfView)
    }

    /// JOIN's framing: behind and over the rider, tipped down so the horizon sits about a third of the way down and the
    /// rider stands whole in the bottom half; up a climb the frame tips up with the road.
    @Test func theChaseCameraFramesTheRoadFromBehindAndAbove() throws {
        let polder = try #require(RouteLibrary.route(id: "polder-loop"))
        let scene = WorldScene()
        scene.update(route: polder, distance: 3000, cadence: 85, speed: 8, dt: 1)
        let bike = scene.avatar.root.position(relativeTo: nil), at = eye(scene)
        let ahead = simd_normalize(road(polder, 3010) - road(polder, 3000))
        let back = simd_dot(SIMD2(bike.x - at.x, bike.z - at.z), simd_normalize(SIMD2(ahead.x, ahead.z)))
        #expect(back > 4 && back < 4.8, "behind: \(back)")
        #expect(at.y - bike.y > 1.9 && at.y - bike.y < 2.3, "over the helmet")
        let flat = looking(scene)
        #expect(abs(asin(flat.y) + RideCameraRig.chasePitch) < 0.03, "tipped down to the road")
        #expect(scene.linkFrame.fieldOfView == RideCameraRig.chaseFieldOfView)
        // The rider's wheels stand in the frame's bottom half: below the middle, above the bottom edge.
        let half = RideCameraRig.chaseFieldOfView / 2 * .pi / 180
        let toWheel = simd_normalize(bike - at)
        let below = asin(-toWheel.y) - asin(-flat.y)
        #expect(below > 0 && below < half, "wheels in frame")

        let alpe = try #require(RouteLibrary.route(id: "alpe-dhuez"))
        let climbing = WorldScene()
        let steep = try #require(stride(from: 3000.0, through: 9000, by: 50).first { alpe.smoothedGrade(at: $0, ahead: 16) > 0.07 })
        climbing.update(route: alpe, distance: steep, cadence: 70, speed: 4, dt: 1)
        #expect(looking(climbing).y > flat.y + 0.04, "tipped up the climb with the road")
    }

    @Test func theRidersEyeBobsWithThePedalStrokeAndMoreOutOfTheSaddle() throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        var rig = RideCameraRig()
        rig.mode = .firstPerson
        func height(crank: Float, cadence: Double, standing: Float) -> Float {
            let s = RideCameraSubject(route: route, distance: 3000, position: .zero, forward: [0, 0, -1], right: [1, 0, 0], lane: 0,
                                      speed: 8, crank: crank, cadence: cadence, standing: standing, sprint: 0, lean: 0)
            return rig.shot(s, dt: 1, fieldOfView: 56).from.y
        }
        let seated = abs(height(crank: .pi / 4, cadence: 90, standing: 0) - height(crank: 3 * .pi / 4, cadence: 90, standing: 0))
        let standing = abs(height(crank: .pi / 4, cadence: 70, standing: 1) - height(crank: 3 * .pi / 4, cadence: 70, standing: 1))
        #expect(seated > 0.005 && seated < 0.012)
        #expect(standing > 0.03)
        #expect(height(crank: .pi / 4, cadence: 0, standing: 0) == height(crank: 3 * .pi / 4, cadence: 0, standing: 0), "still when coasting")
    }

    @Test func roadsideCamerasStandAheadOffTheRoadAndLeapfrogOncePassed() throws {
        let route = try #require(RouteLibrary.route(id: "beech-hills"))
        let scene = WorldScene()
        scene.cameraMode = .roadside
        scene.update(route: route, distance: 6000, cadence: 85, speed: 8, dt: 1 / 60)
        let first = eye(scene)
        // Ahead of the rider, at the road's edge, at a tripod's height.
        let here = road(route, 6000)
        #expect(simd_distance(first, here) > 15 && simd_distance(first, here) < 70)
        #expect(first.y - ground(first) > 1.2)
        let nearest = stride(from: 5950.0, through: 6100, by: 1).map {
            simd_distance(SIMD2(first.x, first.z), SIMD2(road(route, $0).x, road(route, $0).z))
        }.min()!
        #expect(Double(nearest) > route.halfWidth(at: 6030) - 1 && Double(nearest) < route.halfWidth(at: 6030) + 0.2)
        // It stays put while the rider comes by...
        var d = 6000.0
        while simd_distance(eye(scene), first) < 0.01, d < 6200 {
            d += 0.5
            scene.update(route: route, distance: d, cadence: 85, speed: 8, dt: 1 / 60)
        }
        // ...until they're past it, when the next one is set up further on.
        let next = eye(scene)
        #expect(d > 6015)
        #expect(simd_distance(next, road(route, d)) > 15)
        #expect(simd_dot(next - road(route, d), road(route, d + 10) - road(route, d)) > 0, "ahead again")
    }

    @Test func theDroneCirclesHighOverTheRoad() throws {
        let route = try #require(RouteLibrary.route(id: "beech-hills"))
        let scene = WorldScene()
        scene.cameraMode = .drone
        scene.update(route: route, distance: 6000, cadence: 85, speed: 8, dt: 1 / 60)
        let start = eye(scene)
        #expect(start.y - road(route, 6000).y >= RideCameraRig.droneHeight - 0.5)
        for k in 1...600 { scene.update(route: route, distance: 6000 + Double(k) * 0.1, cadence: 85, speed: 8, dt: 1 / 60) }
        let later = eye(scene), here = road(route, 6060)
        let a = SIMD2(start.x, start.z) - SIMD2(road(route, 6000).x, road(route, 6000).z), b = SIMD2(later.x, later.z) - SIMD2(here.x, here.z)
        let turned = acos(max(-1, min(1, simd_dot(simd_normalize(a), simd_normalize(b)))))
        #expect(abs(turned - 2 * .pi * 10 / RideCameraRig.droneLapS) < 0.05, "a twelfth of a lap in 10 s")
    }

    /// Up the hairpins and over the passes, every camera stays over the ground with the hillside never between it and
    /// the rider.
    @Test(arguments: [RideCamera.chase, .firstPerson, .roadside, .drone, .high, .side])
    func noCameraGoesUnderTheGroundOrBehindAHill(_ camera: RideCamera) throws {
        let rig = RideCameraRig()
        let climbs = [("alpe-dhuez", stride(from: 2000.0, through: 14_000, by: 750)), ("high-passes", stride(from: 8000.0, through: 16_000, by: 750))]
        for (id, range) in climbs {
            let route = try #require(RouteLibrary.route(id: id))
            let scene = WorldScene()
            scene.cameraMode = camera
            for d in range {
                scene.update(route: route, distance: d, cadence: 85, speed: 6, dt: 1 / 30)
                let at = eye(scene), rider = road(route, d) + SIMD3(0, 1, 0)
                #expect(at.y > ground(at) + 0.3, "\(camera) under the ground at \(id) \(d)")
                if camera != .firstPerson { #expect(rig.clear(at, rider), "\(camera) behind the hill at \(id) \(d)") }
            }
        }
    }

    @Test func theScriptChangesTheCamera() {
        var script = RideScript("10 camera first; 20 camera drone; 30 camera roadside; 40 camera orbit")
        #expect(script.due(at: 40) == [.camera(.firstPerson), .camera(.drone), .camera(.roadside)])
    }

    @Test func theCleanViewTogglesAndEndsWithTheRide() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        ride.toggleCleanView()
        #expect(ride.isCleanView && ride.cleanViewSince != nil)
        ride.setCamera(.drone)
        #expect(ride.isCleanView, "it stays through a change of camera")
        ride.toggleCleanView()
        #expect(!ride.isCleanView && ride.cleanViewSince == nil)
        ride.setCleanView(true)
        ride.finish()
        #expect(!ride.isCleanView, "the summary always shows")
        ride.setCleanView(true)
        #expect(!ride.isCleanView)
        var script = RideScript("10 clean on; 20 clean off; 30 clean maybe")
        #expect(script.due(at: 30) == [.clean(true), .clean(false)])
        ride.setCamera(.chase)
    }

    @Test func theSummaryHidesTheNamesOverTheRiders() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        #expect(ride.showsWorldOverlays)
        ride.setCleanView(true)
        #expect(!ride.showsWorldOverlays)
        ride.setCleanView(false)
        ride.finish()
        #expect(ride.phase == .finished && !ride.showsWorldOverlays, "no name pokes out above the summary card")
    }

    @Test func cAndTheCommandsChangeTheRidesCamera() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.setCamera(.chase)
        ride.cycleCamera()
        #expect(ride.camera == .firstPerson)
        ride.perform(.cycleCamera)
        #expect(ride.camera == .roadside && ride.remoteStatus.camera == .roadside)
        ride.perform(.camera(.drone))
        #expect(ride.camera == .drone)
        #expect(ZephyrPreferences.rideCamera() == .drone, "kept for the next ride")
        ride.setCamera(.chase)
    }
}

private extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}
