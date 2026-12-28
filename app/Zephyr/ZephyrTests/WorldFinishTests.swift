import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The built-in world's finish after Zephyr World's: limewashed house fronts, stars at night, and the road and
/// terrain photos sampled compressed.
@MainActor
struct WorldFinishTests {
    @Test func housesWearZephyrWorldsLimewashByWhereTheyStand() {
        let transform = Scenery.place(120, 340, 2, turn: 0, scale: 1)
        // look.gd: abs(int(x * 0.37) * 31 + int(z * 0.29) * 17) % 8, z running south.
        let pick = abs(Int(Float(120) * 0.37) * 31 + Int(Float(-340) * 0.29) * 17) % 8
        #expect(SceneryMeshes.facade(transform) == pick)
        var town = SceneryMeshes()
        town.place(.house, variant: 0, Scenery.houses[0], transform: transform)
        #expect(!town.wall.uvs.isEmpty && town.wall.uvs.allSatisfy { $0 == SIMD2(Float(pick), 1) })
        var other = SceneryMeshes()
        other.place(.stoneWall, Scenery.houses[0], transform: transform)
        #expect(other.wall.uvs.allSatisfy { $0.y == 0 })
    }

    @Test func starsComeOutOnClearNightsOnly() throws {
        let night = try WorldWeatherTests.scene(try WorldWeatherTests.atmosphere("night"), route: "polder-loop", at: 3000)
        #expect(night.effects.starlight > 0.5)
        let day = try WorldWeatherTests.scene(try WorldWeatherTests.atmosphere("afternoon"), route: "polder-loop", at: 3000)
        #expect(day.effects.starlight == 0)
        var overcast = try WorldWeatherTests.atmosphere("night")
        overcast.weather.clouds = 1
        let cloudy = try WorldWeatherTests.scene(overcast, route: "polder-loop", at: 3000)
        #expect(cloudy.effects.starlight == 0)
    }

    @Test func roadAndTerrainPhotosLoadAsASTCWithTheirMips() {
        for name in ["asphalt_diff", "asphalt_nor", "pavers_diff", "pavers_nor", "ground_diff", "rock_diff", "sand_diff"] {
            #expect(CompressedTexture.load(name, semantic: name.hasSuffix("_nor") ? .normal : .color) != nil, "\(name)")
        }
    }
}
