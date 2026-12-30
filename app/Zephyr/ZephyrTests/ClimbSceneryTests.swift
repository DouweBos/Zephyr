import Foundation
import simd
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
        let alpe = try climb("alpe-dhuez").hairpins.count
        let stelvio = try climb("stelvio-prato").hairpins.count
        let ventoux = try climb("ventoux-bedoin").hairpins.count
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
        // The west past where Aeolia ended before it grew: Cove Point, the High Dunes, the Gannets and Tern Isle.
        for (x, y) in [(-21_500.0, -8_500.0), (-21_500.0, 5_000.0), (-24_150.0, -3_250.0), (-18_450.0, 9_300.0)] {
            #expect(TileKey.farTiles.contains(TileKey(level: 3, x: Int(floor(x / 4096)), y: Int(floor(y / 4096)))), "\(x), \(y)")
        }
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

    @Test func theVentouxsWeatherStationStandsJustPastItsTop() throws {
        for island in map.islands {
            let road = try climb(island.id), s = road.samples
            let top = s[s.count - 1], before = s[s.count - 6], heading = atan2(top.y - before.y, top.x - before.x)
            let x = top.x + cos(heading) * 45, y = top.y + sin(heading) * 45
            let key = TileKey(level: 0, x: Int(floor(x / 256)), y: Int(floor(y / 256)))
            let towers = Scenery.scatter(key, map: map).instances.filter { $0.kind == .summitTower }
            let ventoux = island.id == "ventoux-bedoin"
            #expect(towers.count == (ventoux ? 1 : 0), "\(island.id)")
            guard ventoux else { continue }
            #expect(abs(Double(towers.first?.transform.columns.3.y ?? 0) - top.elevationM) < 8)
            // Seen from far down the climb: the four-kilometre tile round it carries it too.
            let far = TileKey(level: 3, x: Int(floor(x / 4096)), y: Int(floor(y / 4096)))
            #expect(TerrainTiles.build(far).scenery.instances.contains { $0.kind == .summitTower }, "\(island.id)")
        }
    }
}

/// What dresses each classic climb: its signs, villages, one-offs, walls and snow.
struct ClimbDressingTests {
    private let map = WorldMap.aeolia

    private func island(_ id: String) throws -> (ClimbIsland, Road) {
        let island = try #require(map.islands.first { $0.id == id })
        return (island, try #require(map.roads.first { $0.from == island.footJunction && $0.to == island.topJunction }))
    }

    /// Every near tile's scenery along a climb road between two shares of its length, and the tiles beside if `wide`.
    private func scenery(along road: Road, from: Double = 0, to: Double = 1, wide: Bool = false) -> [SceneryInstance] {
        let samples = road.samples[Int(Double(road.samples.count - 1) * from)...Int(Double(road.samples.count - 1) * to)]
        let reach = wide ? [-1, 0, 1] : [0]
        let keys = Set(samples.flatMap { s in
            reach.flatMap { dx in reach.map { dy in TileKey(level: 0, x: Int(floor(s.x / 256)) + dx, y: Int(floor(s.y / 256)) + dy) } }
        })
        return keys.flatMap { Scenery.scatter($0, map: map).instances }
    }

    @Test func theAlpesHairpinPlatesCarryTheirNumbers() throws {
        let (_, road) = try island("alpe-dhuez")
        let placed = scenery(along: road)
        #expect(placed.filter { $0.kind == .hairpinSign }.count == 21)
        // 21 down to 10 take two glyphs, 9 down to 1 one: 33 on the plates.
        let glyphs = placed.filter { $0.kind == .digit }
        #expect(glyphs.count >= 33)
    }

    @Test func kilometreStonesReadTheirNumbers() throws {
        let (_, road) = try island("ventoux-bedoin")
        let placed = scenery(along: road, from: 0.4, to: 0.6)
        #expect(placed.contains { $0.kind == .kmMarker })
        #expect(placed.contains { $0.kind == .digit && Int($0.variant) == Scenery.percentGlyph })
    }

    @Test func eachClimbHasItsOwnVillage() throws {
        func houses(_ id: String, from: Double, to: Double) throws -> Set<Int> {
            let (_, road) = try island(id)
            return Set(scenery(along: road, from: from, to: to, wide: true).filter { $0.kind == .climbHouse }.map { Int($0.variant) })
        }
        typealias House = Scenery.ClimbHouse
        #expect(try houses("ventoux-bedoin", from: 0, to: 0.03).contains(House.stoneHouse.rawValue), "Bédoin's stone houses")
        #expect(try houses("alpe-dhuez", from: 0.88, to: 1).contains(House.apartments.rawValue), "the Alpe's apartment blocks")
        #expect(try houses("stelvio-prato", from: 0.97, to: 1).contains(House.passHotel.rawValue), "the Stelvio's pass hotels")
        #expect(try !houses("koppenberg", from: 0, to: 1).isDisjoint(with: [House.farmhouse.rawValue, House.barn.rawValue]), "Flemish farms")
        // No generic Aeolia houses on the islands.
        let (_, alpe) = try island("alpe-dhuez")
        #expect(!scenery(along: alpe, from: 0.88, to: 1).contains { $0.kind == .house })
    }

    @Test func theOneOffsStandOnTheirClimbs() throws {
        let features = { (id: String) throws -> Set<Int> in
            let (_, road) = try island(id)
            return Set(scenery(along: road).filter { $0.kind == .climbFeature }.map { Int($0.variant) })
        }
        #expect(try features("ventoux-bedoin") == [Scenery.ClimbFeature.terrace.rawValue])
        #expect(try features("alpe-dhuez") == [Scenery.ClimbFeature.chapel.rawValue])
        #expect(try features("stelvio-prato") == [Scenery.ClimbFeature.passSign.rawValue])
    }

    @Test func theAlpesChapelStandsClearOnHairpinSixteenAtTheRoadsHeight() throws {
        let (alpe, road) = try island("alpe-dhuez")
        let bend = try #require(alpe.numberedHairpins(on: road).first { $0.number == 16 })
        let apex = road.samples[bend.hairpin.index]
        let placed = scenery(along: road, wide: true)
        let chapel = try #require(placed.first { $0.kind == .climbFeature })
        let at = SIMD2(Double(chapel.transform.columns.3.x), -Double(chapel.transform.columns.3.z))
        #expect(hypot(at.x - apex.x, at.y - apex.y) < 30, "on the bend")
        #expect(abs(Double(chapel.transform.columns.3.y) - apex.elevationM) < 1, "at the road's height")
        let houses = placed.filter { $0.kind == .climbHouse }.map { SIMD2(Double($0.transform.columns.3.x), -Double($0.transform.columns.3.z)) }
        #expect(!houses.contains { simd_distance($0, at) < 30 }, "no house over it")
    }

    @Test func theStelvioHasLowParapetsAndSnowWallsUpTop() throws {
        let (stelvio, road) = try island("stelvio-prato")
        let placed = scenery(along: road, from: 0.85, to: 1)
        let parapets = placed.filter { $0.kind == .parapet }
        #expect(!parapets.isEmpty && parapets.allSatisfy { $0.variant == 3 || $0.variant == 1 }, "knee-high stone")
        let banks = placed.filter { $0.kind == .snowBank }
        #expect(banks.count > 150, "nearly unbroken along the top hairpins")
        #expect(banks.allSatisfy { Double($0.transform.columns.3.y) - stelvio.elevationShift > 2540 })
    }

    @Test func theStelviosGlaciersComeDownBesideThePass() throws {
        let tongues = ClimbGlaciers.tongues
        #expect(tongues.count >= 2)
        #expect(tongues.allSatisfy { $0.count >= 10 && $0[0].z > $0[$0.count - 1].z }, "narrowing to a snout")
        let head = try #require(tongues.first?.first)
        #expect(ClimbGlaciers.onIce(x: head.x, y: head.y))
        let far = TileKey(level: 3, x: Int(floor(head.x / 4096)), y: Int(floor(head.y / 4096)))
        var out = SceneryMeshes()
        Scenery.glaciers(far, map: map, into: &out)
        #expect(out.instances.filter { $0.kind == .serac }.count > 20, "seen from afar")
    }

    @Test func snowLiesOnTheStelviosNorthSlopesWithASharpEdge() throws {
        let (stelvio, road) = try island("stelvio-prato")
        let top = road.samples[road.samples.count - 1]
        var shares: [Double] = [], north = 0.0, south = 0.0, northCount = 0.0, southCount = 0.0
        for dx in stride(from: -1200.0, through: 1200, by: 40) {
            for dy in stride(from: -1200.0, through: 1200, by: 40) {
                let x = top.x + dx, y = top.y + dy, altitude = map.height(x: x, y: y) - stelvio.elevationShift
                guard (2500...2800).contains(altitude) else { continue }
                let share = ClimbGlaciers.snow(x: x, y: y, altitude: altitude, map: map)
                shares.append(share)
                let fall = map.height(x: x, y: y - 10) - map.height(x: x, y: y + 10)
                if fall > 4 { north += share; northCount += 1 } else if fall < -4 { south += share; southCount += 1 }
            }
        }
        #expect(north / max(northCount, 1) > 0.5 && north / max(northCount, 1) > 2 * south / max(southCount, 1))
        #expect(Double(shares.filter { $0 > 0.05 && $0 < 0.95 }.count) < Double(shares.count) * 0.1, "a sharp edge")
    }

    @Test func theVentouxSummitRoadIsWalledBothSides() throws {
        let (_, road) = try island("ventoux-bedoin")
        let walls = scenery(along: road, from: 0.975, to: 0.995).filter { $0.kind == .parapet && $0.variant == 4 }
        #expect(walls.count > 100)
    }
}
