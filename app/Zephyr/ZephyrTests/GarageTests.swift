import AppKit
import Foundation
import Metal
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
    @Test func aChoiceSavesToTheProfileWithoutReplanning() async {
        let app = AppSession.mock()
        let plan = app.training.plan
        await app.training.updateLook(WorldLinkTests.garageLook)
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
        if let sky = SkyPainter.image(width: 512, height: 256, sun: WorldLight.sunDirection) {
            stage.light(with: sky)
        }
        try SnapshotWriter.save(try await Self.render(stage.root, camera: stage.camera, width: 900, height: 900),
                                name: "garage-stage")
        stage.dress(RiderLook(build: .woman, skin: .fair, hair: .blond, jersey: .sky, accent: .white, design: .sash, frame: .white))
        stage.turn(by: 1.2)
        try SnapshotWriter.save(try await Self.render(stage.root, camera: stage.camera, width: 900, height: 900),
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

    /// The stage rendered by RealityKit off screen.
    static func render(_ root: Entity, camera: PerspectiveCamera, width: Int = 1600, height: Int = 900) async throws -> CGImage {
        let renderer = try RealityRenderer()
        renderer.entities.append(root)
        renderer.activeCamera = camera
        renderer.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0.6, green: 0.75, blue: 0.9, alpha: 1))
        renderer.cameraSettings.isToneMappingEnabled = true
        let device = try #require(MTLCreateSystemDefaultDevice())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height,
                                                                  mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        // A few frames, so shadows and the light settle.
        for _ in 0..<3 {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                do {
                    try renderer.updateAndRender(deltaTime: 1 / 60, cameraOutput: output, onComplete: { _ in done.resume() })
                } catch {
                    done.resume()
                }
            }
        }
        renderer.entities.removeAll()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let context = try #require(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                                 | CGBitmapInfo.byteOrder32Little.rawValue))
        return try #require(context.makeImage())
    }
}
