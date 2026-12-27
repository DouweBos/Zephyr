import Foundation
import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// Names over the riders: readable near, gone far, never on top of the camera, off when turned off.
@MainActor
@Suite(.serialized)
struct NameTagsTests {
    @Test func tagsFadeWithDistance() {
        #expect(NameTags.opacity(atCameraDistance: 2) == 0)
        #expect(NameTags.opacity(atCameraDistance: 3.5) > 0 && NameTags.opacity(atCameraDistance: 3.5) < 1)
        #expect(NameTags.opacity(atCameraDistance: 6) == 1)
        #expect(NameTags.opacity(atCameraDistance: 18) == 1)
        #expect(NameTags.opacity(atCameraDistance: 30) > 0 && NameTags.opacity(atCameraDistance: 30) < 1)
        #expect(NameTags.opacity(atCameraDistance: 40) == 0)
    }

    @Test func nearerTagsWinWhereTheyOverlap() {
        // A rider straight behind another's tag is hidden; one off to the side keeps theirs.
        let shown = NameTags.uncluttered([SIMD2(0, 0.02), SIMD2(0.03, 0.03), SIMD2(0.4, 0.02), nil])
        #expect(shown == [true, false, true, false])
    }

    @Test func aTagReadsTheNameAndWattsPerKg() throws {
        let group = GroupRide(yourKg: 72, yourFTP: 250, at: 0)
        let bot = try #require(group.bots.first)
        #expect(NameTags.text(bot) == "\(bot.name)\n\(String(format: "%.1f", bot.wattsPerKg)) w/kg")
    }

    @Test func turningThemOffHidesThem() throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let scene = WorldScene()
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1)
        #expect(scene.nameTags.root.isEnabled)
        #expect((1...scene.pack.riders.count).contains(scene.nameTags.root.children.count))
        scene.showsNameTags = false
        scene.update(route: route, distance: 3001, cadence: 85, speed: 8, dt: 1 / 60)
        #expect(!scene.nameTags.root.isEnabled)
    }

    @Test func theBuiltInWorldDrawsThem() async throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let scene = WorldScene()
        let here = route.position(at: 3000)
        scene.loadImmediately(around: here.x, here.y, levels: 0...1)
        for _ in 0..<60 { scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1 / 30) }
        try SnapshotWriter.save(try await WorldRenderSnapshotTests.render(scene), name: "ride-name-tags")
    }
}
