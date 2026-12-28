import CoreGraphics
import Foundation
import Metal
import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// Zephyr Ride's world rendered by RealityKit off screen, with its real shaders: the rider, the scenery models and the
/// road at a few places round the island. Written to `build/snapshots/world/` to look at as the world changes.
@MainActor
@Suite(.serialized)
struct WorldRenderSnapshotTests {
    struct View {
        let name: String, route: String, distance: Double, camera: WorldScene.CameraMode
        init(_ name: String, _ route: String, _ distance: Double, _ camera: WorldScene.CameraMode) {
            self.name = name
            self.route = route
            self.distance = distance
            self.camera = camera
        }
    }

    static let views: [View] = [
        View("polder", "polder-loop", 3000, .chase),
        View("hills", "beech-hills", 6000, .chase),
        View("alpine-switchbacks", "col-du-vent", 9500, .high),
        View("alpine-climb", "col-du-vent", 11_000, .chase),
        View("coast", "lighthouse-loop", 9000, .chase),
        View("village", "harbour-loop", 200, .side),
        View("hairpin", "col-du-vent", 9500, .chase),
        View("cobbles", "polder-classic", 2000, .chase),
        View("bricks", "polder-classic", 100, .chase),
        View("boardwalk", "polder-classic", 19_000, .chase),
        View("gravel", "pinewood-gravel", 7000, .chase),
        View("gravel-side", "pinewood-gravel", 7000, .side),
        View("harbour", "harbour-crit", 500, .chase),
        View("fort-street", "harbour-crit", 1500, .chase),
        View("chapel-wall", "chapel-circuit", 2300, .chase),
        View("vine-lane", "vineyard-lanes", 4000, .chase),
        View("beacon", "beacon-loop", 3400, .chase),
        View("north-bay", "the-long-road", 400, .chase),
        View("polder-corner", "polder-loop", 8300, .high),
        View("belfry", "three-walls", 9100, .chase),
        View("market-hall", "valley-circuit", 6080, .chase),
        View("chapel", "three-walls", 11_800, .chase),
        View("beacon-tower", "ridgeway", 12_120, .chase),
        View("fort", "harbour-crit", 2450, .chase),
        View("refuge", "high-passes", 8900, .chase),
        View("sprint", "harbour-crit", 560, .chase),
        View("seven-mills", "mills-and-marsh", 7000, .chase),
        View("windmill-corner", "polder-loop", 11_700, .chase),
        View("north-bay-street", "the-long-road", 120, .side),
        View("sprint-board", "harbour-crit", 680, .chase),
        View("mills-sprint", "polder-loop", 9550, .chase),
        View("climb-arch", "beacon-loop", 2450, .chase),
        View("climb-finish", "beacon-loop", 4850, .chase),
        View("lake", "beacon-loop", 11_000, .chase),
        View("river-bridge", "pinewood-gravel", 20_100, .chase),
        View("dunes", "north-coast", 11_700, .chase),
        View("col-north-traverse", "the-long-road", 3000, .chase),
        View("col-east", "high-passes", 11_900, .high),
        View("vent-shoulder", "high-passes", 15_000, .chase),
        View("quay", "harbour-crit", 600, .high),
        View("promenade-side", "harbour-crit", 700, .side)
    ] + climbViews

    /// The classic climbs: their bridges, feet, hairpins and tops, by kilometres up the climb (negative: on the bridge).
    static let climbViews: [View] = [
        View("ventoux-bridgehead", "ventoux-bedoin", 400, .chase),
        View("ventoux-viaduct", "ventoux-bedoin", up("ventoux-bedoin", -3), .high),
        View("ventoux-foot", "ventoux-bedoin", up("ventoux-bedoin", 0.5), .chase),
        View("ventoux-forest", "ventoux-bedoin", up("ventoux-bedoin", 10), .chase),
        View("ventoux-summit", "ventoux-bedoin", up("ventoux-bedoin", 21.2), .chase),
        View("alpe-bridge", "alpe-dhuez", up("alpe-dhuez", -3.5), .high),
        View("alpe-hairpins", "alpe-dhuez", up("alpe-dhuez", 4), .high),
        View("stelvio-bridge", "stelvio-prato", up("stelvio-prato", -2.5), .high),
        View("stelvio-hairpins", "stelvio-prato", up("stelvio-prato", 21.5), .high),
        View("stelvio-top", "stelvio-prato", up("stelvio-prato", 24.8), .chase),
        View("koppenberg-causeway", "koppenberg", up("koppenberg", -2), .chase),
        View("koppenberg-cobbles", "koppenberg", up("koppenberg", 1.4), .chase),
        View("ventoux-kilometre", "ventoux-bedoin", up("ventoux-bedoin", 11.56), .chase),
        View("ventoux-chalet", "ventoux-bedoin", up("ventoux-bedoin", 15.6), .chase),
        View("ventoux-moonscape", "ventoux-bedoin", up("ventoux-bedoin", 18.5), .chase),
        View("ventoux-top", "ventoux-bedoin", up("ventoux-bedoin", 21.5), .chase),
        View("ventoux-bedoin-terrace", "ventoux-bedoin", up("ventoux-bedoin", 0.1), .chase),
        View("alpe-foot", "alpe-dhuez", up("alpe-dhuez", 0.3), .chase),
        View("alpe-hairpin-sign", "alpe-dhuez", up("alpe-dhuez", 1.095), .chase),
        View("alpe-la-garde", "alpe-dhuez", up("alpe-dhuez", 3.36), .chase),
        View("alpe-huez", "alpe-dhuez", up("alpe-dhuez", 9.25), .chase),
        View("alpe-chapel", "alpe-dhuez", up("alpe-dhuez", 3.47), .high),
        View("alpe-top", "alpe-dhuez", up("alpe-dhuez", 13.2), .chase),
        View("stelvio-foot", "stelvio-prato", up("stelvio-prato", 0.5), .chase),
        View("stelvio-snow", "stelvio-prato", up("stelvio-prato", 23.6), .high),
        View("stelvio-glacier", "stelvio-prato", up("stelvio-prato", 25.59), .chase),
        View("koppenberg-lane", "koppenberg", up("koppenberg", 0.6), .chase),
        View("koppenberg-steep", "koppenberg", up("koppenberg", 1.25), .chase)
    ]

    /// Route metres `km` up a classic climb's road from its foot (negative: back toward the bridgehead), where its route
    /// first passes that point of the road.
    static func up(_ id: String, _ km: Double) -> Double {
        let map = WorldMap.aeolia
        guard let island = map.islands.first(where: { $0.id == id }), let route = RouteLibrary.route(id: id),
              let road = map.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction }) else { return 0 }
        let target = road.samples[min(road.samples.count - 1, Int(max(0, km) * 1000 / Route.spacing))]
        let reached = route.points.first { hypot($0.x - target.x, $0.y - target.y) < 15 }?.distanceM ?? 0
        return reached + min(0, km) * 1000
    }

    @Test(arguments: views.map(\.name))
    func scene(name: String) async throws {
        // TEST_RUNNER_WORLD_VIEWS=polder,dunes renders only those.
        if let only = ProcessInfo.processInfo.environment["WORLD_VIEWS"]?.split(separator: ","), !only.contains(where: { $0 == name }) {
            return
        }
        let view = try #require(Self.views.first { $0.name == name })
        let route = try #require(RouteLibrary.route(id: view.route))
        let scene = WorldScene()
        scene.cameraMode = view.camera
        let here = route.position(at: view.distance)
        scene.loadImmediately(around: here.x, here.y)
        scene.update(route: route, distance: view.distance, cadence: 85, speed: 8, dt: 1)
        let image = try await Self.render(scene)
        try SnapshotWriter.save(image, name: "scene-\(name)")
    }

    /// The built-in world's light at dusk, at night and under cloud: the sun and the sky's tint follow the atmosphere.
    @Test(arguments: ["golden", "dusk", "night", "overcast"])
    func atmosphere(name: String) async throws {
        let atmosphere = try #require(WorldLinkTests.atmospheres.first { $0.0 == name }?.1)
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let scene = WorldScene()
        scene.atmosphere = atmosphere
        let here = route.position(at: 3000)
        scene.loadImmediately(around: here.x, here.y)
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1)
        try SnapshotWriter.save(try await Self.render(scene), name: "scene-atmosphere-\(name)")
    }

    @Test func rider() async throws {
        let scene = WorldScene()
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let here = route.position(at: 3000)
        scene.loadImmediately(around: here.x, here.y, levels: 0...0)
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1)
        // Front three-quarter, close in.
        let rider = scene.avatar.root.position(relativeTo: nil)
        let forward = scene.avatar.root.convert(direction: [0, 0, -1], to: nil)
        let right = scene.avatar.root.convert(direction: [1, 0, 0], to: nil)
        scene.camera.look(at: rider + [0, 0.8, 0], from: rider + forward * 2.6 + right * 1.6 + [0, 1.2, 0], relativeTo: nil)
        try SnapshotWriter.save(try await Self.render(scene), name: "asset-rider-front")
        scene.camera.look(at: rider + [0, 0.7, 0], from: rider + right * 2.8 + [0, 0.9, 0], relativeTo: nil)
        try SnapshotWriter.save(try await Self.render(scene), name: "asset-rider-side")
    }

    @Test func sceneryModels() async throws {
        let scene = WorldScene()
        let models: [SceneryMeshes] = Scenery.broadleaf + Scenery.conifers + [Scenery.poplar, Scenery.rocks[0],
                                                                                Scenery.houses[0], Scenery.windmillWithSails,
                                                                                Scenery.lighthouse]
        // A lineup on a flat lawn by the sea, away from everything else.
        var lineup = SceneryMeshes()
        // 14 m apart, the windmill's sails given room either side.
        let windmillIndex = models.count - 2
        let xs = models.indices.map { Float($0) * 14 + ($0 >= windmillIndex ? 12 : 0) + ($0 > windmillIndex ? 12 : 0) }
        for (k, model) in models.enumerated() {
            var m = matrix_identity_float4x4
            m.columns.3 = SIMD4(xs[k], 0, 0, 1)
            lineup.append(model, transform: m)
        }
        let geometry = TileGeometry(key: TileKey(level: 0, x: 999, y: 999), terrain: Self.lawn(), road: WorldMesh(),
                                    scenery: lineup)
        let stage = Entity()
        stage.position = [0, 400, 0]
        scene.root.addChild(stage)
        scene.install(geometry)
        scene.root.children[scene.root.children.count - 1].setParent(stage, preservingWorldTransform: false)
        scene.avatar.root.position = [-12, 400, 6]
        scene.camera.look(at: [xs[models.count - 1] / 2, 408, 0], from: [xs[models.count - 1] / 2, 420, 120], relativeTo: nil)
        try SnapshotWriter.save(try await Self.render(scene, width: 2000, height: 700), name: "asset-scenery")
        // The smock mill up close, from the front three-quarter where the sails face.
        let mill = SIMD3<Float>(xs[windmillIndex], 400, 0)
        scene.camera.look(at: mill + [0, 13, 0], from: mill + [-26, 9, -34], relativeTo: nil)
        try SnapshotWriter.save(try await Self.render(scene, width: 1200, height: 1200), name: "asset-windmill")
    }

    static func lawn() -> WorldMesh {
        var mesh = WorldMesh()
        let ids = [SIMD3<Float>(-40, 0, -40), [200, 0, -40], [200, 0, 40], [-40, 0, 40]].map {
            mesh.vertex($0, [0, 1, 0], [50, 0])
        }
        mesh.triangle(ids[0], ids[2], ids[1])
        mesh.triangle(ids[0], ids[3], ids[2])
        return mesh
    }

    // MARK: Rendering

    static func render(_ scene: WorldScene, width: Int = 1600, height: Int = 900) async throws -> CGImage {
        await scene.materials.landCover.painting?.value
        if let sky = scene.skyImage(width: 1024, height: 512) {
            scene.applySky(sky)
        }
        return try await render(scene.root, camera: scene.camera, width: width, height: height)
    }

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
