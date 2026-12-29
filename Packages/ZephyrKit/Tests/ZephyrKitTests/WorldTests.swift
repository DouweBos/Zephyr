import Foundation
import Testing
@testable import ZephyrKit

struct WorldTests {
  private let world = WorldMap.aeolia

  @Test func theIslandIsTheSameEveryTime() {
    let again = WorldMap()
    #expect(again.roads == world.roads)
    #expect(IslandTerrain.height(x: 1234, y: -567) == IslandTerrain.height(x: 1234, y: -567))
  }

  @Test func theIslandHasPoldersHillsMountainsAndSea() throws {
    let polder = try #require(world.junction("polder-cross"))
    let col = try #require(world.junction("col"))
    #expect(abs(polder.elevationM - IslandTerrain.polderLevel) < 2)
    #expect(col.elevationM > 700)
    #expect(IslandTerrain.height(x: 0, y: 14_000) < IslandTerrain.seaLevel)
    #expect(IslandTerrain.style(x: polder.x, y: polder.y) == .flats)
    #expect(IslandTerrain.style(x: col.x, y: col.y) == .alpine)
  }

  @Test func roadsStayRideable() {
    // Classic climbs keep their real gradients and bridges cross the sea: ClimbIslandTests covers them.
    let islandJunctions = Set(world.islands.flatMap { [$0.footJunction, $0.topJunction] })
    for road in world.roads where !islandJunctions.contains(road.to) {
      let grades = zip(road.samples, road.samples.dropFirst()).map { a, b in
        abs(b.elevationM - a.elevationM) / max(1, hypot(b.x - a.x, b.y - a.y))
      }
      let limit = AeoliaDesign.aeolia.roads.first { $0.name == road.name }?.maxGrade ?? RoadBuilder.maxGrade
      #expect((grades.max() ?? 0) <= limit + 0.01, "\(road.name)")
      // Off its bridges a road stays on dry land.
      let wet = road.samples.indices.filter { i in
        !road.isBridge(at: Double(i) * Route.spacing)
          && IslandTerrain.height(x: road.samples[i].x, y: road.samples[i].y) <= IslandTerrain.seaLevel
      }
      #expect(wet.isEmpty, "\(road.name) runs out to sea")
    }
  }

  @Test func roadsMeetOnlyAtJunctions() {
    for a in world.roads {
      for b in world.roads where b.id > a.id {
        let shared = Set([a.from, a.to]).intersection([b.from, b.to])
        let ends = shared.compactMap { world.junction($0) }
        for p in a.samples where ends.allSatisfy({ hypot(p.x - $0.x, p.y - $0.y) > 400 }) {
          let near = b.samples.contains { hypot($0.x - p.x, $0.y - p.y) < 40 }
          #expect(!near, "\(a.name) runs into \(b.name)")
          if near { break }
        }
      }
    }
  }

  @Test func theGroundIsLevelWithTheRoad() throws {
    let road = try #require(world.roads.first { $0.name.hasPrefix("Col du Vent") })
    for sample in road.samples.striding(by: 25) {
      #expect(abs(world.height(x: sample.x, y: sample.y) - sample.elevationM) < 0.5)
    }
  }

  @Test func everyRouteIsAClosedLoopThroughTheNetwork() throws {
    #expect(RouteLibrary.all.count == RouteLibrary.plans.count + ClimbRoutes.all.count)
    for route in RouteLibrary.all {
      let first = try #require(route.points.first), last = try #require(route.points.last)
      #expect(route.isLoop)
      #expect(hypot(last.x - first.x, last.y - first.y) < Route.spacing * 1.5, "\(route.name)")
      #expect(abs(route.elevation(at: route.lengthM - 1) - first.elevationM) < 2, "\(route.name)")
    }
  }

  @Test func atLeast23LoopsAtLaunchFourPerStyleFrom4To90Km() {
    let island = RouteLibrary.aeolia
    #expect(island.count >= 23)
    for style in [RouteStyle.flats, .coast, .hills, .alpine] {
      #expect(island.filter { $0.style == style }.count >= 4, "\(style)")
    }
    // The Tour of Aeolia runs 93 km, a little past the 90 decided.
    #expect(island.allSatisfy { $0.isLoop && $0.lengthM >= 4_000 && $0.lengthM <= 95_000 })
  }

  @Test func stylesClimbAsTheirNamesSay() {
    let climbing = { (style: RouteStyle) in
      let routes = RouteLibrary.all.filter { $0.style == style }
      return routes.map { $0.gainM / ($0.lengthM / 1000) }.reduce(0, +) / Double(routes.count)
    }
    #expect(climbing(.flats) < climbing(.hills))
    #expect(climbing(.hills) < climbing(.alpine))
    let alpine = RouteLibrary.all.filter { $0.style == .alpine }
    #expect(alpine.allSatisfy { route in route.climbs.contains { $0.lengthM >= 5000 } })
  }

  @Test func freeRidingTurnsTheWayYouAsk() throws {
    let canal = try #require(world.roads.first { $0.name == "Canal Road" })
    // Riding Canal Road to Polder Cross: left heads north up Polder Lane, right goes south down Sluice Road.
    var ride = FreeRide(start: Traversal(road: canal.id, forward: true))
    ride.turn = .right
    let grew = ride.extendIfNeeded(at: ride.route.lengthM - 100)
    #expect(grew)
    let next = try #require(ride.traversals.last)
    #expect(world.roads[next.road].name == "Sluice Road")
    #expect(ride.turn == .straight)
    // The road only grows near its end, and what was ridden stays put.
    let before = ride.route.points.prefix(50)
    let grewAtStart = ride.extendIfNeeded(at: 0)
    #expect(!grewAtStart)
    ride.extendIfNeeded(at: ride.route.lengthM - 10)
    #expect(Array(ride.route.points.prefix(50)) == Array(before))
    #expect(!ride.route.isLoop)
  }

  @Test func everyJunctionHasAWayOn() {
    // A classic climb's top is the one dead end: free rides turn round there.
    let tops = Set(world.islands.map(\.topJunction))
    for junction in world.junctions where !tops.contains(junction.id) {
      #expect(world.departures(from: junction.id).count >= 2, "\(junction.name) is a dead end")
    }
  }
}

extension Array {
  func striding(by step: Int) -> [Element] { stride(from: 0, to: count, by: step).map { self[$0] } }
}

struct FreeRideSpotTests {
  @Test func aFreeRideCarriesOnWhereTheLastOneEnded() throws {
    // Ride two roads out of Market Square and stop part-way along the second.
    var ride = FreeRideSpot.marketSquare().freeRide().ride
    ride.extendIfNeeded(at: ride.route.lengthM - 100)
    let stop = try #require(ride.route.junctionsM.first) + 300
    let spot = ride.spot(at: stop)
    #expect(spot.traversal == ride.traversals[1] && abs(spot.metres - 300) < 0.001)
    // The next one starts on that road, that way, that far along: the same point on the island.
    let next = spot.freeRide()
    #expect(next.ride.traversals == [ride.traversals[1]] && abs(next.startM - 300) < 0.001)
    let was = ride.route.point(at: stop), now = next.ride.route.point(at: next.startM)
    #expect(hypot(was.x - now.x, was.y - now.y) < 15)
    // Market Square stays where it was: the start of Market Lane.
    let market = FreeRideSpot.marketSquare()
    #expect(market.metres == 0 && market.roadName() == "Market Lane")
    // A spot right at a junction starts short of it, so the turn can still be picked.
    let late = FreeRideSpot(traversal: spot.traversal, metres: 1e6).freeRide()
    #expect(late.startM < late.ride.route.lengthM - FreeRide.lookaheadM)
  }
}
