import Foundation
import Testing
@testable import ZephyrKit

struct ClimbIslandTests {
  private let world = WorldMap.aeolia

  @Test func everyClassicClimbIsBundled() {
    #expect(world.islands.map(\.id) == ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"])
    #expect(world.islands.allSatisfy { !$0.climb.attribution.isEmpty })
  }

  @Test func climbsMatchTheirPublishedFigures() {
    for island in world.islands {
      let real = island.climb.published, ours = island.climb.simulated
      // The Koppenberg's road runs in over the flat to the foot, so only its gain compares, and loosely.
      guard island.id != "koppenberg" else {
        #expect(abs(ours.gainM - real.gainM) <= real.gainM * 0.1)
        continue
      }
      #expect(abs(ours.gainM - real.gainM) <= real.gainM * 0.03, "\(island.id) gain")
      #expect(abs(ours.lengthKm - real.lengthKm) <= real.lengthKm * 0.05, "\(island.id) length")
      #expect(abs(ours.averagePct - real.averagePct) <= 0.6, "\(island.id) average")
    }
  }

  @Test func islandsStandApartInTheSea() {
    func land(_ height: (Double, Double) -> Double?, _ xs: StrideThrough<Double>, _ ys: StrideThrough<Double>) -> [(Double, Double)] {
      xs.flatMap { x in ys.compactMap { y in (height(x, y) ?? -1) > 0 ? (x, y) : nil } }
    }
    let aeolia = land({ IslandTerrain.height(x: $0, y: $1) }, stride(from: -25_000, through: 16_000, by: 300),
                      stride(from: -14_000, through: 14_000, by: 300))
    let islands = world.islands.map { i in
      land({ i.height(x: $0, y: $1) }, stride(from: i.minX, through: i.maxX, by: 300), stride(from: i.minY, through: i.maxY, by: 300))
    }
    func gap(_ a: [(Double, Double)], _ b: [(Double, Double)]) -> Double {
      a.map { p in b.map { hypot($0.0 - p.0, $0.1 - p.1) }.min() ?? .infinity }.min() ?? .infinity
    }
    for (island, cells) in zip(world.islands, islands) {
      #expect(!cells.isEmpty)
      #expect(gap(cells, aeolia) >= 1200, "\(island.id) touches Aeolia")
    }
    for i in islands.indices { for j in islands.indices where j > i { #expect(gap(islands[i], islands[j]) >= 3000) } }
  }

  @Test func theGroundRisesWithTheClimb() {
    for island in world.islands {
      let road = island.road
      // Widened hairpins swing out over the slope onto platforms built up from it.
      let bends = world.roads.first { $0.to == island.topJunction }?.hairpins.map { s in s.index } ?? []
      let climb = world.roads.first { $0.to == island.topJunction }?.samples ?? []
      let platforms = bends.map { climb[$0] }
      let off = road.filter { p in
        abs((island.height(x: p.x, y: p.y) ?? -100) - p.elevationM) > 6 && !platforms.contains { hypot($0.x - p.x, $0.y - p.y) < 40 }
      }
      #expect(Double(off.count) / Double(road.count) < 0.02, "\(island.id): \(off.count) of \(road.count)")
      #expect(world.island(x: road[road.count / 2].x, y: road[road.count / 2].y)?.id == island.id)
    }
  }

  @Test func bridgesJoinEachClimbToItsBridgehead() throws {
    for island in world.islands {
      let bridge = try #require(world.roads.first { $0.from == island.bridgehead && $0.to == island.footJunction })
      let climb = try #require(world.roads.first { $0.from == island.footJunction && $0.to == island.topJunction })
      let grades = zip(bridge.samples, bridge.samples.dropFirst()).map { abs($1.elevationM - $0.elevationM) / Route.spacing }
      #expect((grades.max() ?? 1) <= 0.06, "\(bridge.name)")
      #expect(bridge.lengthM > 3000 && bridge.lengthM < 9000, "\(bridge.name)")
      #expect((world.decks[bridge.id] != nil) == island.bridge.isDeck)
      #expect(world.departures(from: island.topJunction).count == 1, "the top is a dead end")
      #expect(climb.samples.last!.elevationM - climb.samples[0].elevationM > 50)
      for road in [bridge, climb] {
        #expect(road.surfaces.allSatisfy { $0.halfWidth <= Road.climbHalfWidth }, "\(road.name) is a two-lane road")
      }
    }
  }

  @Test func theSeaStaysUnderABridgeDeck() throws {
    let island = try #require(world.islands.first { $0.bridge == .viaduct })
    let bridge = try #require(world.roads.first { $0.to == island.footJunction })
    let middle = bridge.samples[bridge.samples.count / 2]
    #expect(world.height(x: middle.x, y: middle.y) < IslandTerrain.seaLevel)
    let causeway = try #require(world.islands.first { $0.bridge == .causeway })
    let raised = try #require(world.roads.first { $0.to == causeway.footJunction })
    let mid = raised.samples[raised.samples.count / 2]
    #expect(abs(world.height(x: mid.x, y: mid.y) - mid.elevationM) < 0.5)
  }

  @Test func classicRoutesRideTheRealClimb() throws {
    #expect(TestRoutes.classics.count == world.islands.count)
    for route in TestRoutes.classics {
      let island = try #require(ClimbRoutes.island(for: route))
      #expect(route.style == .classic)
      #expect(TestRoutes.route(id: route.id) != nil)
      let top = try #require(route.points.max { $0.elevationM < $1.elevationM })
      let foot = try #require(world.junction(island.footJunction))
      #expect(abs(top.elevationM - foot.elevationM - island.climb.simulated.gainM) < 5)
    }
  }

  @Test func theKoppenbergIsCobbled() throws {
    let route = try #require(TestRoutes.route(id: "koppenberg"))
    #expect(route.surfaces.contains { $0.surface == .cobbles && $0.name == "Koppenberg" && $0.lengthM > 400 })
  }

  @Test func hairpinsTurnTightOnAFlatterPlatform() throws {
    let passes = world.roads.filter { $0.roadClass == .pass && !$0.hairpins.isEmpty }
    #expect(passes.count >= 4, "the Alpe, the Stelvio, the Ventoux and the col have hairpins")
    for road in passes {
      let s = road.samples, bends = road.hairpins.filter { $0.index > 1 && $0.index < s.count - 2 }
      func grade(_ i: Int) -> Double { abs(s[i + 1].elevationM - s[i - 1].elevationM) / (2 * Route.spacing) }
      func radius(_ i: Int) -> Double { Hairpins.radius(s.map { ($0.x, $0.y) }, at: i) }
      // The surveyed climbs' turns are swung out and lie flatter; the col keeps its even grade for intervals.
      if world.islands.contains(where: { $0.topJunction == road.to }) {
        let mean = abs(s[s.count - 1].elevationM - s[0].elevationM) / road.lengthM
        let apex = bends.map { grade($0.index) }.reduce(0, +) / Double(bends.count)
        #expect(apex <= mean * 0.8, "\(road.name): \(apex) through its bends against \(mean)")
      }
      let tight = bends.filter { (7...18).contains(radius($0.index)) }
      #expect(Double(tight.count) >= Double(bends.count) * 0.6, "\(road.name): \(tight.count) of \(bends.count) turn 7–18 m")
      // Widened turns keep clear of the legs stacked beside them.
      let touching = s.indices.contains { i in
        stride(from: i + 8, to: min(s.count, i + 400), by: 1).contains { hypot(s[$0].x - s[i].x, s[$0].y - s[i].y) < 2 * road.halfWidth + 1 }
      }
      #expect(!touching, "\(road.name) runs into itself")
    }
  }
}
