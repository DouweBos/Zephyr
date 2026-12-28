import Foundation
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The towns as the app builds them: terraces of narrow town houses facing their streets, and stone quays in the harbours.
struct TownSceneryTests {
    private let map = WorldMap.aeolia

    private func tiles(round x: Double, _ y: Double, reach: Double) -> [SceneryMeshes] {
        let low = (x: Int(floor((x - reach) / 256)), y: Int(floor((y - reach) / 256)))
        let high = (x: Int(floor((x + reach) / 256)), y: Int(floor((y + reach) / 256)))
        return (low.y...high.y).flatMap { j in (low.x...high.x).map { i in Scenery.scatter(TileKey(level: 0, x: i, y: j), map: map) } }
    }

    private func position(_ t: simd_float4x4) -> (x: Double, y: Double) { (Double(t.columns.3.x), -Double(t.columns.3.z)) }

    @Test func thePromenadeIsTerracedOnItsLandwardSide() throws {
        let road = try #require(map.roads.first { $0.name == "The Promenade" })
        let middle = road.samples[road.samples.count / 2]
        let houses = tiles(round: middle.x, middle.y, reach: 700).flatMap(\.instances).filter {
            $0.kind == .house && Scenery.townHouses.contains(Int($0.variant))
        }
        var fronting = 0
        for house in houses {
            let p = position(house.transform)
            guard let hit = map.nearestRoad(x: p.x, y: p.y), hit.road == road.id, hit.distanceM < 16 else { continue }
            fronting += 1
            // Each front (local +x) faces the street.
            let s = try #require(road.samples.min { hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y) })
            let toRoad = SIMD2(s.x - p.x, s.y - p.y)
            let front = SIMD2(Double(house.transform.columns.0.x), -Double(house.transform.columns.0.z))
            #expect(simd_dot(simd_normalize(toRoad), simd_normalize(front)) > 0.7)
        }
        #expect(fronting > 40, "\(fronting) houses front the Promenade")
        let fronts = Set(houses.map(\.variant))
        #expect(fronts.count >= 6, "the terrace mixes its fronts")
    }

    @Test func theLighthouseStandsAmongRocksOnOpenTurf() throws {
        let light = try #require(Landmark.aeolia.first { $0.kind == .lighthouse })
        let near = tiles(round: light.x, light.y, reach: 160).flatMap(\.instances).filter {
            let p = position($0.transform)
            return hypot(p.x - light.x, p.y - light.y) < 150
        }
        let rocks = near.filter { $0.kind == .rock }.count
        let trees = near.filter { [.broadleaf, .conifer, .poplar].contains($0.kind) && {
            let p = position($0.transform)
            return hypot(p.x - light.x, p.y - light.y) < 70
        }($0) }.count
        #expect(rocks >= 12, "\(rocks) rocks on the headland")
        #expect(trees == 0, "\(trees) trees round the lighthouse")
    }

    @Test func harboursHaveQuays() throws {
        for id in ["havenmouth", "quay", "north-bay"] {
            let town = try #require(map.junction(id))
            let quays = tiles(round: town.x, town.y, reach: 420).flatMap(\.instances).filter { $0.kind == .quay }
            #expect(quays.count > 8, "\(id): \(quays.count) lengths of quay")
            for quay in quays {
                let p = position(quay.transform)
                // On the shore: dry behind the wall, the sea in front of it.
                let out = SIMD2(Double(quay.transform.columns.0.x), -Double(quay.transform.columns.0.z))
                #expect(map.height(x: p.x - out.x * 3, y: p.y - out.y * 3) > map.height(x: p.x + out.x * 3, y: p.y + out.y * 3))
            }
        }
    }

    @Test func noHouseStandsOnTheBeach() {
        // Every town within half a kilometre of the sea, from Havenmouth to North Bay.
        let coastal = map.towns.filter { t in
            stride(from: 0.0, to: 6.28, by: 0.4).contains { a in map.terrain(x: t.x + cos(a) * 500, y: t.y + sin(a) * 500) < 0 }
        }
        #expect(coastal.count >= 3)
        // Not the street fronts or the harbours' warehouses: the Promenade's terrace and the quays face the sea on purpose.
        var onBeach: [String] = []
        for town in coastal {
            for tile in tiles(round: town.x, town.y, reach: 250) {
                for i in tile.instances where i.kind == .house && !Scenery.townHouses.contains(Int(i.variant))
                    && Int(i.variant) != Scenery.warehouse {
                    let p = position(i.transform)
                    if Scenery.onTheShore(x: p.x, y: p.y, map: map) { onBeach.append("\(Int(p.x)), \(Int(p.y)) by \(town.name)") }
                }
            }
        }
        let count = onBeach.count, first = onBeach.prefix(5).joined(separator: "; ")
        #expect(count == 0, "\(count) houses on the beach: \(first)")
    }
}
