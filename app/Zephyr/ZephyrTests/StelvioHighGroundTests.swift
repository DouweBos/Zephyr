import Foundation
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The Stelvio above 2,300 m: its ploughed snow wall, its tundra and the glaciers riders see from the top hairpins.
struct StelvioHighGroundTests {
    private let map = WorldMap.aeolia

    private func stelvio() throws -> (ClimbIsland, Road) {
        let island = try #require(map.islands.first { $0.id == "stelvio-prato" })
        return (island, try #require(map.roads.first { $0.from == island.footJunction && $0.to == island.topJunction }))
    }

    @Test func theSnowWallIsOneContinuousPloughedWall() throws {
        let (_, road) = try stelvio()
        let upper: ArraySlice<RoadSample> = road.samples[(road.samples.count * 85 / 100)...]
        let keys = Set(upper.map { (s: RoadSample) -> TileKey in TileKey(level: 0, x: Int(floor(s.x / 256)), y: Int(floor(s.y / 256))) })
        var out = SceneryMeshes()
        for key in keys { Scenery.snowWalls(key, map: map, into: &out) }
        let walls = out.instances
        let at: [SIMD2<Float>] = walls.map { SIMD2($0.transform.columns.3.x, $0.transform.columns.3.z) }
        // Runs 4 m long every 3.2 m: each overlaps its neighbour, and only the odd gap breaks the wall.
        let joined = at.indices.filter { i in at.indices.contains { j in j != i && simd_distance(at[j], at[i]) < 3.6 } }
        #expect(walls.count > 150)
        #expect(Double(joined.count) > Double(at.count) * 0.95)
        // A sheer cut face toward the road, from below the verge to most of its height.
        let face = Scenery.snowBanks[0].paint.positions.filter { $0.z == 0 }.map(\.y)
        #expect((face.min() ?? 0) < -0.3 && (face.max() ?? 0) > 0.75)
        // Heights from 1.3 m, rising toward the top.
        let heights = walls.map { Double($0.transform.columns.1.y) }
        #expect((heights.min() ?? 0) >= 1.29 && (heights.max() ?? 0) <= 2.21)
    }

    @Test func aboveThePasturesTheGroundIsTundra() throws {
        let (island, road) = try stelvio()
        let top = road.samples[road.samples.count - 1]
        var tundra = 0, open = 0
        for dx in stride(from: -1500.0, through: 1500, by: 50) {
            for dy in stride(from: -1500.0, through: 1500, by: 50) {
                let x = top.x + dx, y = top.y + dy, height = map.height(x: x, y: y)
                guard map.island(x: x, y: y)?.id == island.id, (2450...2700).contains(height - island.elevationShift),
                      island.cover(x: x, y: y) != .rock else { continue }
                let packed = -Double(TerrainTiles.groundCover(x, y, height: height, level: 0, map: map).packed) - 1
                let rock = Int(packed.rounded(.down)) % 10, snow = Int(packed.rounded(.down)) / 10
                guard snow == 0 else { continue }
                open += 1
                if (1...8).contains(rock) && packed.truncatingRemainder(dividingBy: 1) > 0.9 { tundra += 1 }
            }
        }
        #expect(open > 100)
        #expect(Double(tundra) > Double(open) * 0.9, "turf in patches between scree, not pasture")
    }

    @Test func ridersOnTheTopHairpinsLookStraightAtAGlacier() throws {
        let (island, road) = try stelvio()
        let ice = ClimbGlaciers.tongues.flatMap { tongue in stride(from: tongue.count / 3, to: tongue.count, by: 3).map { tongue[$0] } }
        let s = road.samples
        let views = stride(from: s.count / 2, to: s.count - 2, by: 4).filter { s[$0].elevationM - island.elevationShift > 2450 }.filter { i in
            let eye = s[i], heading = atan2(s[i + 2].y - eye.y, s[i + 2].x - eye.x), from = eye.elevationM + 2
            return ice.filter { p in
                guard abs(remainder(atan2(p.y - eye.y, p.x - eye.x) - heading, 2 * .pi)) < 0.4 else { return false }
                let to = map.height(x: p.x, y: p.y) + 4
                return (1..<40).allSatisfy { k in
                    let t = Double(k) / 40
                    return map.height(x: eye.x + (p.x - eye.x) * t, y: eye.y + (p.y - eye.y) * t) < from + (to - from) * t - 1
                }
            }.count >= 3
        }
        #expect(views.count >= 3, "ice dead ahead, over the ground, from several points on the top hairpins")
    }
}
