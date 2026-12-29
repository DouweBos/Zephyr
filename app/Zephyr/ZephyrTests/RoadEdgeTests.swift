import Foundation
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// Each road class's edges as the app builds them, and the class carried to the shaders in the road mesh.
struct RoadEdgeTests {
    private let map = WorldMap.aeolia

    private func edges(along name: String, every step: Int = 40) throws -> [SceneryInstance] {
        let road = try #require(map.roads.first { $0.name == name })
        let keys = Set(stride(from: 0, to: road.samples.count, by: step).map { i -> TileKey in
            let s = road.samples[i]
            return TileKey(level: 0, x: Int(floor(s.x / 256)), y: Int(floor(s.y / 256)))
        })
        return keys.flatMap { Scenery.scatter($0, map: map).instances }
    }

    @Test func eachClassHasItsEdges() throws {
        let col = try edges(along: "Col du Vent, south side") + edges(along: "Col du Vent, east side")
        #expect(col.filter { $0.kind == .snowPole }.count > 20, "snow poles up the col")
        #expect(col.contains { $0.kind == .parapet && $0.variant < 2 }, "parapets on the drops")
        let lanes = try edges(along: "Vine Lane", every: 20) + edges(along: "Coombe Lane", every: 20)
        #expect(lanes.filter { $0.kind == .shrub }.count > 50, "hedgerows")
        #expect(lanes.contains { $0.kind == .stoneWall }, "dry-stone walls")
        let coast = try edges(along: "Corniche", every: 20) + edges(along: "Cliff Road", every: 20)
        #expect(coast.contains { $0.kind == .parapet && $0.variant == 2 }, "a wall on the sea side")
    }

    @Test func shrubsAndBouldersKeepOffTheTarmac() throws {
        let near = try edges(along: "Vine Lane", every: 20) + edges(along: "Coombe Lane", every: 20)
            + edges(along: "Col du Vent, south side") + edges(along: "Col du Vent, east side")
        var checked = 0
        for item in near where item.kind == .shrub || item.kind == .rock {
            let reach = item.kind == .shrub ? 1.6 : Scenery.rockSpreadM(Int(item.variant))
            let x = Double(item.transform.columns.3.x), y = -Double(item.transform.columns.3.z)
            guard let road = map.nearestRoad(x: x, y: y), !road.bridge else { continue }
            let scale = Double(simd_length(SIMD3(item.transform.columns.0.x, item.transform.columns.0.y, item.transform.columns.0.z)))
            #expect(road.distanceM - road.halfWidth - reach * scale > 0.1, "\(item.kind) at \(Int(x)), \(Int(y)) reaches the road")
            checked += 1
        }
        #expect(checked > 50)
    }

    @Test func theInsideOfALaneBendKeepsAClearVerge() throws {
        let island = try #require(map.islands.first { $0.id == "koppenberg" })
        let lanes = map.roads.filter { road in
            road.roadClass == .lane && (road.to == island.topJunction || road.name == "Vine Lane" || road.name == "Coombe Lane")
        }
        var bends = 0
        for road in lanes {
            for metres in stride(from: 40.0, to: road.lengthM - 40, by: 10) {
                let turn = Scenery.bendTurn(road, at: metres)
                guard abs(turn) > Scenery.bendClearTurn else { continue }
                let p = Scenery.point(on: road, at: metres)
                let key = TileKey(level: 0, x: Int(floor(p.x / 256)), y: Int(floor(p.y / 256)))
                // A point on the inside verge, 2 m past the tarmac's edge.
                let side = turn > 0 ? -1.0 : 1.0
                let out = (road.halfWidth + 2) * side
                let inside = (x: p.x + sin(p.heading) * out, y: p.y - cos(p.heading) * out)
                let crowding = Scenery.scatter(key, map: map).instances.filter { item in
                    item.kind == .shrub && hypot(Double(item.transform.columns.3.x) - inside.x, -Double(item.transform.columns.3.z) - inside.y) < 2
                }
                #expect(crowding.isEmpty, "\(road.name) at \(Int(metres)) m")
                bends += 1
            }
        }
        #expect(bends > 5)
    }

    @Test func hairpinsAreWalledRoundTheirOutside() throws {
        let island = try #require(map.islands.first { $0.id == "alpe-dhuez" })
        let road = try #require(map.roads.first { $0.to == island.topJunction })
        var walled = 0
        for bend in road.hairpins {
            let s = road.samples[bend.index]
            let key = TileKey(level: 0, x: Int(floor(s.x / 256)), y: Int(floor(s.y / 256)))
            let a = road.samples[bend.index - 1], b = road.samples[bend.index + 1]
            let heading = atan2(b.y - a.y, b.x - a.x)
            let outside = (x: s.x + sin(heading) * bend.turn * 10, y: s.y - cos(heading) * bend.turn * 10)
            let walls = Scenery.scatter(key, map: map).instances.filter { $0.kind == .parapet && $0.variant == 0 }
            if walls.contains(where: { hypot(Double($0.transform.columns.3.x) - outside.x, -Double($0.transform.columns.3.z) - outside.y) < 25 }) {
                walled += 1
            }
        }
        #expect(walled >= road.hairpins.count * 3 / 4, "\(walled) of \(road.hairpins.count) hairpins walled")
    }

    @Test func roadClassesPackIntoTheMesh() {
        for roadClass in RoadClass.allCases {
            for surface in RoadSurface.allCases {
                for offset in [-6.9, -2.0, 0.0, 3.1, 7.0] {
                    let packed = RoadProfile.unpack(RoadProfile.packedU(offset: offset, surface: surface, roadClass: roadClass))
                    #expect(packed.roadClass == roadClass && packed.surface == surface && abs(Double(packed.offset) - offset) < 0.001)
                }
            }
        }
        // Every class's cross-section has the same columns, so the road blends from one to the next.
        let columns = Set(RoadClass.allCases.flatMap { c in RoadSurface.allCases.map { RoadProfile.across($0, roadClass: c).count } })
        #expect(columns.count == 1)
    }
}
