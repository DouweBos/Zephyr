import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// Zephyr World's body on the built-in world's riders, posed as rider_pose.gd poses it.
@MainActor
struct RiderPoseTests {
    @Test(arguments: [RiderLook.Build.climber, .rouleur, .woman, .sprinter])
    func everyBuildWearsItsBodyWithFeetOnThePedals(build: RiderLook.Build) throws {
        var kit = RiderAvatar.Kit()
        kit.build = build
        let rider = RiderAvatar(kit: kit)
        for crank in stride(from: Float(0), to: 2 * .pi, by: .pi / 3) {
            rider.pedal(crank: crank, speed: 8, dt: 0.1)
            let pose = try #require(rider.dressed?.pose)
            // The right ankle sits over its pedal, a few centimetres above the axle and behind it.
            let pedal = rider.sized(RiderAvatar.bottomBracket + SIMD3(0.105, -cos(crank) * 0.17, sin(crank) * 0.17))
            #expect(simd_distance(pose.position(of: "foot_r"), pedal + SIMD3(0, 0.07, 0.04) * rider.frameScale) < 0.03)
        }
    }

    @Test func sprintingTheBikeSwingsAndTheHandsGoToTheDrops() async throws {
        let rider = RiderAvatar()
        rider.pedal(crank: .pi / 2, speed: 8, dt: 0.1)
        let seated = try #require(rider.dressed?.pose)
        let hips = seated.position(of: "pelvis")
        #expect(simd_distance(seated.position(of: "hand_l"), seated.drop("l")) > 0.1)
        #expect(rider.rock == matrix_identity_float4x4)
        rider.pedal(crank: .pi / 2, speed: 12, dt: 0.1, standing: 1, sprint: 1)
        let sprint = try #require(rider.dressed?.pose)
        #expect(simd_distance(sprint.position(of: "hand_l"), sprint.drop("l")) < 0.01)
        // Hips up off the saddle and forward over the cranks.
        #expect(sprint.position(of: "pelvis").y > hips.y && sprint.position(of: "pelvis").z < hips.z - 0.05)
        // Mid-stroke on the right pedal the bike leans away from it, the full sprint's 15 degrees.
        #expect(abs(asin(rider.rock.columns.0.y) + 15 * .pi / 180) < 0.01)
        let link = rider.linkPieces[0], body = rider.pieces[0].entity.transformMatrix(relativeTo: nil)
        #expect(simd_distance(link.columns.1, body.columns.1) > 0.1)

        let scene = WorldScene()
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let here = route.position(at: 3000)
        scene.loadImmediately(around: here.x, here.y, levels: 0...0)
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1)
        scene.avatar.pedal(crank: .pi / 2, speed: 12, dt: 0.1, standing: 1, sprint: 1)
        let at = scene.avatar.root.position(relativeTo: nil)
        let forward = scene.avatar.root.convert(direction: [0, 0, -1], to: nil)
        let right = scene.avatar.root.convert(direction: [1, 0, 0], to: nil)
        scene.camera.look(at: at + [0, 0.8, 0], from: at + forward * 2.6 + right * 1.6 + [0, 1.2, 0], relativeTo: nil)
        try SnapshotWriter.save(try await WorldRenderSnapshotTests.render(scene), name: "asset-rider-sprint")
    }
}
