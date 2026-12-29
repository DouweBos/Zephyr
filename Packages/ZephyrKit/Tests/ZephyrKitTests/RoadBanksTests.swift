import Foundation
import Testing
@testable import ZephyrKit

struct RoadBanksTests {
  private let world = WorldMap.aeolia

  /// Points `side` metres right of every 25th sample of the island's roads, off bridges.
  private func beside(_ side: Double) -> [(x: Double, y: Double)] {
    world.roads.flatMap { road -> [(x: Double, y: Double)] in
      let s = road.samples
      return stride(from: 1, to: s.count - 1, by: 25).compactMap { i -> (x: Double, y: Double)? in
        guard !road.isBridge(at: Double(i) * Route.spacing) else { return nil }
        let dx = s[i + 1].x - s[i - 1].x, dy = s[i + 1].y - s[i - 1].y, l = max(1e-6, hypot(dx, dy))
        return (s[i].x + dy / l * side, s[i].y - dx / l * side)
      }
    }
  }

  private func rise(_ p: (x: Double, y: Double)) -> Double {
    guard let road = world.nearestRoad(x: p.x, y: p.y) else { return 0 }
    let raw = world.terrain(x: p.x, y: p.y)
    let onClimb = world.islands.contains { $0.contains(x: p.x, y: p.y) }
    return world.banks.bank(p.x, p.y, road: road, roadClass: world.roads[road.road].roadClass, raw: raw, onClimb: onClimb).rise
  }

  @Test func banksRiseBesideStretchesOfOpenRoad() {
    let crests = beside(16).map(rise)
    let banked = crests.filter { $0 > 0.6 }.count
    // Stretches, not everywhere: a share of the roadside, with open gaps between.
    #expect(banked > crests.count / 10, "\(banked) of \(crests.count)")
    #expect(banked < crests.count * 3 / 4, "\(banked) of \(crests.count)")
    #expect((crests.max() ?? 0) < RoadBanks.hillM * 1.2)
  }

  @Test func theRoadAndItsShoulderStayWhereTheyAre() {
    for p in beside(4) { #expect(rise(p) == 0) }
  }

  @Test func banksKeepOffJunctionsAndTowns() throws {
    for junction in world.junctions {
      for angle in stride(from: 0.0, to: 2 * Double.pi, by: Double.pi / 4) {
        let p = (x: junction.x + cos(angle) * 20, y: junction.y + sin(angle) * 20)
        #expect(rise(p) == 0, "\(junction.id)")
      }
    }
    let market = try #require(world.junction("market"))
    #expect(world.banks.open(market.x + 150, market.y) == 0)
  }

  @Test func polderRoadsRunBesideDitchesInStretches() {
    // The middle of a ditch, on every road, by each road's own verge.
    let points = world.roads.filter { $0.roadClass != .dyke }.flatMap { road -> [(x: Double, y: Double)] in
      let s = road.samples
      return stride(from: 1, to: s.count - 1, by: 7).compactMap { i -> (x: Double, y: Double)? in
        let metres = Double(i) * Route.spacing
        guard !road.isBridge(at: metres) else { return nil }
        let side = RoadBanks.ditchMiddleM - RoadSurface.asphalt.vergeM(halfWidth: WorldMap.roadHalfWidth)
          + road.surface(at: metres).vergeM(halfWidth: road.halfWidth(at: metres))
        let dx = s[i + 1].x - s[i - 1].x, dy = s[i + 1].y - s[i - 1].y, l = max(1e-6, hypot(dx, dy))
        let p = (x: s[i].x + dy / l * side, y: s[i].y - dx / l * side)
        return IslandTerrain.polder(x: p.x, y: p.y) > 0.8 && world.nearestRoad(x: p.x, y: p.y)?.road == road.id ? p : nil
      }
    }
    let ditched = points.filter { rise($0) < -0.6 }
    #expect(ditched.count > points.count / 5, "\(ditched.count) of \(points.count)")
    #expect(ditched.count < points.count * 4 / 5, "\(ditched.count) of \(points.count)")
    // None off the polder.
    #expect(beside(12).filter { IslandTerrain.polder(x: $0.x, y: $0.y) < 0.3 }.allSatisfy { rise($0) > -0.01 })
  }
}
