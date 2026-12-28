import Foundation
import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The built-in world's night and weather, after Zephyr World's: the air, fog, wet roads, lamps, riders' lights and
/// rain follow the atmosphere. Stills go to `build/snapshots/world/` beside the Godot renders of the same atmospheres.
@MainActor
@Suite(.serialized)
struct WorldWeatherTests {
    static func atmosphere(_ name: String) throws -> Atmosphere {
        try #require(WorldLinkTests.atmospheres.first { $0.0 == name }?.1)
    }

    static func scene(_ atmosphere: Atmosphere, route id: String, at distance: Double,
                      camera: WorldScene.CameraMode = .chase) throws -> WorldScene {
        let route = try #require(RouteLibrary.route(id: id))
        let scene = WorldScene()
        scene.atmosphere = atmosphere
        scene.cameraMode = camera
        let here = route.position(at: distance)
        scene.loadImmediately(around: here.x, here.y)
        scene.update(route: route, distance: distance, cadence: 85, speed: 8, dt: 1)
        return scene
    }

    @Test func theAirFollowsTheHourAndTheWeather() throws {
        let day = AirAndWeather(try Self.atmosphere("afternoon"), air: WorldScene.air(try Self.atmosphere("afternoon")))
        let night = AirAndWeather(try Self.atmosphere("night"), air: WorldScene.air(try Self.atmosphere("night")))
        let fog = AirAndWeather(try Self.atmosphere("fog"), air: WorldScene.air(try Self.atmosphere("fog")))
        let rain = AirAndWeather(try Self.atmosphere("rain"), air: WorldScene.air(try Self.atmosphere("rain")))
        // Night's air is dark, so distant hills don't glow against a night sky.
        #expect(simd_reduce_add(night.air) < simd_reduce_add(day.air) * 0.3)
        #expect(day.weather == .zero)
        #expect(night.weather.z > 0.95)
        #expect(fog.weather.x > 0.85 && rain.weather.x > 0.15 && rain.weather.x < fog.weather.x)
        #expect(rain.weather.y == 1 && rain.falling.x == 1)
        // The sRGB round trip the palette's weather texel goes through.
        for v: Float in [0, 0.002, 0.2, 0.5, 1] {
            let s = AirAndWeather.encode(v)
            let back = s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
            #expect(abs(back - v) < 1e-4)
        }
    }

    @Test func atNightTheLampsNearestTheCameraAndTheRidersLightsComeOn() throws {
        let scene = try Self.scene(try Self.atmosphere("night"), route: "harbour-loop", at: 200, camera: .side)
        let lamps = scene.effects.root.children.compactMap { $0 as? PointLight }
        let lit = lamps.filter { $0.isEnabled }.count
        #expect(lamps.count == WeatherEffects.lampLights)
        #expect(lit == WeatherEffects.lampLights)
        #expect(scene.effects.lights > 0.95)
        let day = try Self.scene(try Self.atmosphere("afternoon"), route: "harbour-loop", at: 200, camera: .side)
        let litByDay = day.effects.root.children.compactMap { $0 as? PointLight }.filter { $0.isEnabled }.count
        #expect(litByDay == 0)
    }

    @Test func lampPostsCarryAGlobeEach() {
        let post = SceneryInstance(kind: .lampPost, variant: 0, transform: matrix_identity_float4x4)
        let wall = SceneryInstance(kind: .stoneWall, variant: 0, transform: matrix_identity_float4x4)
        let globes = TilePart.globes([post, wall, post])
        let one = TilePart.globes([post])
        #expect(globes.triangleCount == one.triangleCount * 2)
        let top = one.positions.map(\.y).max() ?? 0
        #expect(abs(top - (TilePart.lampHead.y + 0.07)) < 0.01)
    }

    @Test func rainIsOneMeshOfStreaksRoundTheCamera() {
        let curtain = WeatherEffects.curtain()
        // Two cards a streak, two triangles a card, and the two that hold the bounds open.
        #expect(curtain.triangleCount == 1200 * 4 + 2)
        let ys = curtain.positions.map(\.y)
        #expect(ys.min() == 0 && (ys.max() ?? 0) > 16)
    }

    @Test(arguments: ["night", "rain", "fog", "night-rain"])
    func stills(name: String) async throws {
        let atmosphere = try Self.atmosphere(name)
        let polder = try Self.scene(atmosphere, route: "polder-loop", at: 3000)
        try SnapshotWriter.save(try await WorldRenderSnapshotTests.render(polder), name: "scene-weather-\(name)")
        let village = try Self.scene(atmosphere, route: "harbour-loop", at: 200, camera: .side)
        try SnapshotWriter.save(try await WorldRenderSnapshotTests.render(village), name: "scene-village-\(name)")
    }
}
