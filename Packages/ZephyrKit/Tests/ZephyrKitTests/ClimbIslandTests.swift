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
    let aeolia = land({ IslandTerrain.height(x: $0, y: $1) }, stride(from: -16_000, through: 16_000, by: 300),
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
      let off = road.filter { abs((island.height(x: $0.x, y: $0.y) ?? -100) - $0.elevationM) > 6 }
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
    #expect(ClimbRoutes.all.count == world.islands.count)
    for route in ClimbRoutes.all {
      let island = try #require(ClimbRoutes.island(for: route))
      #expect(route.style == .classic)
      #expect(RouteLibrary.route(id: route.id) != nil)
      let top = try #require(route.points.max { $0.elevationM < $1.elevationM })
      let foot = try #require(world.junction(island.footJunction))
      #expect(abs(top.elevationM - foot.elevationM - island.climb.simulated.gainM) < 5)
    }
  }

  @Test func theKoppenbergIsCobbled() throws {
    let route = try #require(RouteLibrary.route(id: "koppenberg"))
    #expect(route.surfaces.contains { $0.surface == .cobbles && $0.name == "Koppenberg" && $0.lengthM > 400 })
  }
}
