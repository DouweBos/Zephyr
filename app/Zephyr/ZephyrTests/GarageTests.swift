import AppKit
import Foundation
import RealityKit
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The Garage: a choice saves to the profile (which syncs) without re-planning, dresses the rider on its stage and in
/// the ride, and renders to `build/snapshots/world/` (`garage-*`).
@MainActor
@Suite(.serialized)
struct GarageTests {
    @Test func aChoiceSavesToTheProfileWithoutReplanning() {
        let app = AppSession.mock()
        let plan = app.training.plan
        app.training.updateLook(WorldLinkTests.garageLook)
        #expect(app.training.profile.look == WorldLinkTests.garageLook)
        #expect(app.training.plan == plan)
    }

    @Test func theLookDressesTheRider() {
        let look = WorldLinkTests.garageLook
        let avatar = RiderAvatar(kit: RiderAvatar.Kit(look: look))
        #expect(avatar.build == .sprinter)
        let resolve = { (color: Color) in color.resolve(in: EnvironmentValues()) }
        let parts = avatar.pieces.flatMap(\.parts).map(\.1)
        #expect(parts.contains { $0.cover == .jersey && resolve($0.color) == resolve(Theme.World.kit(.orange)) })
        #expect(parts.contains { $0.cover == .helmet && resolve($0.color) == resolve(Theme.World.kit(.black)) })
        #expect(parts.contains { $0.finish == .lens && resolve($0.color) == resolve(Theme.World.lens(.gold)) })
        let stage = GarageStage(look: .standard)
        stage.dress(look)
        #expect(stage.avatar.look == look)
    }

    @Test func theStageRenders() async throws {
        let stage = GarageStage(look: WorldLinkTests.garageLook)
        if let sky = SkyPainter.image(width: 512, height: 256, palette: SkyPainter.palette, sun: WorldMaterials.sunDirection) {
            stage.light(with: sky)
        }
        try SnapshotWriter.save(try await WorldRenderSnapshotTests.render(stage.root, camera: stage.camera, width: 900, height: 900),
                                name: "garage-stage")
        stage.dress(RiderLook(build: .woman, skin: .fair, hair: .blond, jersey: .sky, accent: .white, design: .sash, frame: .white))
        stage.turn(by: 1.2)
        try SnapshotWriter.save(try await WorldRenderSnapshotTests.render(stage.root, camera: stage.camera, width: 900, height: 900),
                                name: "garage-stage-woman")
    }

    @Test func theOptionsRender() throws {
        let view = GarageOptions(look: WorldLinkTests.garageLook) { _ in }
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: 380, height: 1500)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: "garage-options")
    }
}
