import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The classic climbs' islands as the app builds them: hairpins found for their signs, far tiles reaching them.
struct ClimbSceneryTests {
    private let map = WorldMap.aeolia

    private func climb(_ id: String) throws -> Road {
        let island = try #require(map.islands.first { $0.id == id })
        return try #require(map.roads.first { $0.from == island.footJunction && $0.to == island.topJunction })
    }

    @Test func hairpinsAreFoundOnTheClimbs() throws {
        let alpe = ClimbFurniture.hairpins(try climb("alpe-dhuez").samples).count
        let stelvio = ClimbFurniture.hairpins(try climb("stelvio-prato").samples).count
        let ventoux = ClimbFurniture.hairpins(try climb("ventoux-bedoin").samples).count
        // The Alpe's 21 and the Stelvio's 48, give or take bends the survey rounds off or splits.
        #expect((17...25).contains(alpe), "Alpe d'Huez: \(alpe)")
        #expect((38...54).contains(stelvio), "Stelvio: \(stelvio)")
        #expect(ventoux < alpe)
    }

    @Test func farTilesReachTheIslands() throws {
        for island in map.islands {
            let middle = island.road[island.road.count / 2]
            let key = TileKey(level: 3, x: Int(floor(middle.x / 4096)), y: Int(floor(middle.y / 4096)))
            #expect(TileKey.farTiles.contains(key), "\(island.id)")
        }
        #expect(TileKey.farTiles.contains(TileKey(level: 3, x: 0, y: 0)))
    }

    @Test func islandGroundPacksItsCover() throws {
        let island = try #require(map.islands.first { $0.id == "stelvio-prato" })
        let top = island.road[island.road.count - 1]
        let cover = TerrainTiles.groundCover(top.x, top.y, height: top.elevationM, level: 0, map: map)
        #expect(cover.packed < 0)
        #expect(cover.forest == 0)
        let aeolia = TerrainTiles.groundCover(0, 0, height: 50, level: 0, map: map)
        #expect(aeolia.packed >= 0)
    }
}
