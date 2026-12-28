import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The built-in world's finish after Zephyr World's: limewashed house fronts, stars at night, the road and terrain
/// photos sampled compressed, and the ground painted from Aeolia's land cover.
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

    @Test func theGroundIsPaintedFromTheLandCover() async throws {
        let cover = LandCover.aeolia
        let materials = WorldMaterials()
        let terrain = try #require(materials.terrain as? CustomMaterial)
        #expect(terrain.roughness.texture != nil && terrain.metallic.texture != nil)
        await materials.landCover.painting?.value
        #expect(materials.landCover.regions?.width == cover.width && materials.landCover.regions?.height == cover.height)
        let rect = LandCover.rect
        #expect(terrain.custom.value == rect)
        // The shader's (x, -z) over the rect lands in the texel the picture holds for that point.
        for biome in LandCover.channels {
            let c = try #require(LandCover.channels.firstIndex(of: biome))
            let k = try #require((0..<(cover.width * cover.height)).max { cover.texels[$0 * 4 + c] < cover.texels[$1 * 4 + c] })
            #expect(cover.texels[k * 4 + c] > 200, "\(biome)")
            let x = cover.minX + Double(k % cover.width) * cover.step, y = cover.minY + Double(k / cover.width) * cover.step
            let u = (Float(x) - rect.x) / rect.z, v = (Float(y) - rect.y) / rect.w
            #expect(Int(u * Float(cover.width)) == k % cover.width && Int(v * Float(cover.height)) == k / cover.width)
            #expect(cover.weight(biome, x: x, y: y) == Double(cover.texels[k * 4 + c]) / 255)
        }
    }

    @Test func lampsAndLitWindowsGlowAndLampsStreakOnWetGround() throws {
        #expect(WorldMaterials().glow is CustomMaterial)
        // The town tile with the most glass.
        let size = TileKey.sizes[0]
        let tiles: [TileGeometry] = WorldMap.aeolia.towns.prefix(6).map { town in
            TerrainTiles.build(TileKey(level: 0, x: Int(floor(town.x / size)), y: Int(floor(town.y / size))))
        }
        let geometry = try #require(tiles.max { $0.scenery.glass.positions.count < $1.scenery.glass.positions.count })
        let key = geometry.key
        let glow = NightGlow.mesh(geometry)
        let lamps: Int = geometry.scenery.instances.filter { $0.kind == .lampPost }.count
        let panes: Int = NightGlow.panes(geometry.scenery.glass).count
        // A halo and a streak per lamp, a halo per pane face; four corners each.
        #expect(panes > 20)
        let cards: Int = lamps * 2 + panes
        #expect(glow.positions.count == cards * 4)
        #expect(NightGlow.mesh(TerrainTiles.build(TileKey(level: 1, x: key.x, y: key.y))).isEmpty)
    }
}
