import Foundation
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// Each of Aeolia's regions grows its own scenery, in its own pattern.
struct RegionSceneryTests {
    private let map = WorldMap.aeolia

    /// The near tiles in a 768 m square round a point, kilometres as the design gives them.
    private func around(_ km: (Double, Double)) -> [SceneryInstance] {
        let cx = Int(floor(km.0 * 1000 / 256)), cy = Int(floor(km.1 * 1000 / 256))
        return (cx - 1...cx + 1).flatMap { x in
            (cy - 1...cy + 1).flatMap { y in Scenery.scatter(TileKey(level: 0, x: x, y: y), map: map).instances }
        }
    }

    @Test func eachRegionGrowsItsOwn() {
        let vines = around((4.5, -5.5))
        #expect(vines.filter { $0.kind == .vineBlock }.count > 100, "vine rows across the Vineyards")
        let dunes = around((-6.5, 7.6))
        #expect(dunes.filter { $0.kind == .tussock && $0.variant == 1 }.count > 200, "marram on the dunes")
        let heath = around((0.5, 4.6))
        #expect(heath.filter { $0.kind == .shrub }.count > 100, "heather and gorse on the Ridgeway")
        #expect(heath.filter { $0.kind == .broadleaf }.count < heath.filter { $0.kind == .shrub }.count / 5, "open heath, few trees")
    }

    @Test func theSaltmarshHasReedsPoolsAndMarshGrass() throws {
        let road = try #require(map.roads.first { $0.name == "Saltmarsh Lane" })
        let deck = try #require(road.surfaces.first { $0.surface == .boardwalk })
        let mid = road.samples[Int((deck.startM + deck.endM) / 2 / Route.spacing)]
        let marsh = around((mid.x / 1000, mid.y / 1000))
        #expect(marsh.filter { $0.kind == .tussock && $0.variant == 0 }.count > 100, "reed beds")
        #expect(marsh.filter { $0.kind == .tussock && $0.variant == 1 }.count > 100, "marsh grass")
        #expect(marsh.contains { $0.kind == .pool }, "pools of open water")
    }

    @Test func theDownsAreHedgedInFields() {
        let downs = around((-3.5, 0.5))
        let hedges = downs.filter { $0.kind == .shrub }
        #expect(hedges.count > 150, "\(hedges.count) hedge shrubs")
        // Hedges line the field edges: most shrubs stand in a few long rows, not scattered.
        let rows = Dictionary(grouping: hedges) { Int((Double($0.transform.columns.3.x) / 5).rounded()) }
        let lined = rows.values.filter { $0.count >= 8 }.reduce(0) { $0 + $1.count }
        #expect(Double(lined) > Double(hedges.count) * 0.3)
    }

    @Test func vinesStandInRowsOnPostsAndWires() {
        let block = Scenery.vineBlock
        // Two posts and two wires a row, a stem and an arm per vine, and a head of leaf cards on each of the 32 vines.
        #expect(block.iron.triangleCount == 4 * 2 * 12)
        #expect(block.leaves.triangleCount >= 32 * 4 * 6, "\(block.leaves.triangleCount) leaf triangles")
        let heads = block.leaves.positions.map(\.y)
        #expect((heads.min() ?? 0) > 0.4, "the stems stand bare under the leaves")
        // The rows fall on the world's 1.25 m lines, so the terrain's alleys run between them.
        let rows = Set(block.trunk.positions.filter { $0.y > 1.5 }.map { (($0.z + 1.25) / 2.5).rounded() })
        #expect(rows.count == 4)
    }
}
