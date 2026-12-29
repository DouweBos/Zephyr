import Foundation
import Testing
@testable import ZephyrKit

/// The island as spec/composites/aeolia-world-design.md draws it: harbours on the sea, walls, winding lanes, square
/// polder corners and a route for every taste.
struct AeoliaDesignTests {
  private let world = WorldMap.aeolia

  @Test func harbourTownsSitOnTheSea() throws {
    for id in ["havenmouth", "quay", "north-bay", "saltpans"] {
      let town = try #require(world.junction(id))
      #expect(town.elevationM < 6, "\(town.name) at \(town.elevationM) m")
      let seaNearby = stride(from: 0.0, to: 2 * .pi, by: .pi / 16).contains { angle in
        IslandTerrain.height(x: town.x + cos(angle) * 1300, y: town.y + sin(angle) * 1300) < IslandTerrain.seaLevel
      }
      #expect(seaNearby, "\(town.name) is out of sight of the sea")
    }
  }

  @Test func theIslandGrewWestIntoTheNewPolderAndTheOldIsle() throws {
    // Beyond the old sea dyke at x = -11 km: flat reclaimed polder, the Old Isle rolling above it.
    for (x, y) in [(-19_000.0, -5_000.0), (-14_000.0, -2_000.0), (-20_000.0, 0.0)] {
      #expect(IslandTerrain.style(x: x, y: y) == .flats && abs(IslandTerrain.height(x: x, y: y) - 1.5) < 1.5, "\(x), \(y)")
    }
    #expect(IslandTerrain.height(x: -18_600, y: 5_200) > 70)
    #expect(IslandTerrain.height(x: -23_500, y: 0) < IslandTerrain.seaLevel)
    let routes = Dictionary(uniqueKeysWithValues: RouteLibrary.aeolia.map { ($0.id, $0) })
    let ring = try #require(routes["newland-ring"]), tour = try #require(routes["grand-tour"])
    #expect(abs(ring.lengthM - 20_000) < 2_000 && ring.gainM < 20)
    #expect(tour.lengthM <= 90_000 && tour.lengthM > 80_000)
    #expect(try #require(routes["isle-circuit"]).lengthM > 38_000)
    let straight = try #require(world.roads.first { $0.name == "Westgate Road" })
    #expect(straight.lengthM > 5_000 && Self.steepest(straight) < 0.02)
  }

  @Test func theEastCoastRoadClimbsTheVentShoulderOnTheHillside() throws {
    let road = try #require(world.roads.first { $0.name == "East Coast Road" && $0.to == "east-bay" })
    // Its last climb to East Bay lies on the shoulder's flank, not on a bank above it.
    let climb = road.samples.suffix(road.samples.count / 4)
    let worst = climb.map { $0.elevationM - AeoliaLand.shared.ground(x: $0.x, y: $0.y) }.max() ?? 0
    #expect(worst < 12, "the road \(worst) m above the ground")
  }

  @Test func harbourBasinsComeToANarrowQuayAtTheirStreets() throws {
    for id in ["havenmouth", "quay", "north-bay"] {
      let town = try #require(world.junction(id))
      // Metres of street within the town fronting the water: dry quay a few metres past the kerb, deep water past it.
      var frontage = 0.0
      for road in world.roads where world.decks[road.id] == nil {
        for (k, s) in road.samples.enumerated().dropLast() where hypot(s.x - town.x, s.y - town.y) < 250 {
          let next = road.samples[k + 1], heading = atan2(next.y - s.y, next.x - s.x)
          let edge = road.halfWidth(at: Double(k) * Route.spacing)
          for side in [1.0, -1.0] {
            let at = { (d: Double) in world.height(x: s.x + sin(heading) * side * d, y: s.y - cos(heading) * side * d) }
            if at(edge + WorldMap.quayWidthM - 3) > 1, at(edge + WorldMap.quayWidthM + 6) < -2.8 { frontage += Route.spacing }
          }
        }
      }
      #expect(frontage > 150, "\(id): \(frontage) m of street on the water")
    }
  }

  @Test func theChapelWallIsTheSteepestRoad() throws {
    let wall = try #require(world.roads.first { $0.name == "Chapel Wall" })
    // On Aeolia itself: the classic climbs off the coast keep their real, steeper ramps.
    let islandRoads = Set(world.islands.flatMap { [$0.footJunction, $0.topJunction] })
    let steepest = world.roads.filter { !islandRoads.contains($0.to) }.map { road in (road.name, Self.steepest(road)) }
      .max { $0.1 < $1.1 }
    #expect(steepest?.0 == "Chapel Wall")
    #expect(Self.steepest(wall) > 0.11)
    #expect(wall.surface(at: wall.lengthM - 50) == .cobbles)
  }

  @Test func lanesWindAndPolderRoadsTurnSquare() throws {
    let lane = try #require(world.roads.first { $0.name == "Vine Lane" })
    #expect(Self.tightestBend(lane) < 150)
    let polder = try #require(world.roads.first { $0.name == "Mill Dyke" })
    #expect(Self.tightestBend(polder) < 40)
    // Between its corners a polder road runs dead straight.
    let headings = Self.headings(polder)
    let straight = zip(headings, headings.dropFirst()).filter { abs(remainder($1 - $0, 2 * .pi)) < 0.002 }.count
    #expect(Double(straight) > Double(headings.count) * 0.8)
  }

  @Test func lanesAndTracksAreNarrowAndTheGroupStaysOnThem() throws {
    let lane = try #require(world.roads.first { $0.name == "Vine Lane" })
    #expect(lane.halfWidth == RoadClass.lane.halfWidth)
    let route = try #require(RouteLibrary.route(id: "pinewood-gravel"))
    let gravel = try #require(route.surfaces.first { $0.surface == .gravel && $0.lengthM > 500 })
    let middle = (gravel.startM + gravel.endM) / 2
    #expect(route.halfWidth(at: middle) == RoadSurface.gravel.narrowHalfWidth)
    // Every lane the group rides in lands on the track once shifted towards the centre.
    let shift = route.laneShift(at: middle), hw = route.halfWidth(at: middle)
    #expect(GroupRide.laneRange.lowerBound - shift > -hw && GroupRide.laneRange.upperBound - shift < hw)
    // The road narrows over tens of metres, not in a step.
    #expect(abs(route.halfWidth(at: gravel.startM) - route.halfWidth(at: gravel.startM - 10)) < 0.6)
  }

  @Test func everyRoadClassIsLaidAndTheGroupFitsOnIt() throws {
    let classes = Dictionary(grouping: world.roads, by: \.roadClass)
    #expect(Set(classes.keys) == Set(RoadClass.allCases))
    #expect(classes[.pass]?.filter { $0.name.hasPrefix("Col du Vent") }.count == 3)
    #expect(classes[.dyke]?.map(\.name).contains("Long Dyke") == true)
    #expect(classes[.coast]?.map(\.name).contains("Corniche") == true)
    #expect(world.islands.allSatisfy { island in world.roads.filter { $0.from == island.footJunction }.allSatisfy { $0.roadClass == (island.id == "koppenberg" ? .lane : .pass) } })
    for roadClass in RoadClass.allCases {
      // 5–6 m of tarmac on a pass, about 4 m on a lane, a single lane on a dyke.
      let hw = roadClass.halfWidth, shift = max(0, WorldMap.roadHalfWidth - hw) * 0.95
      #expect(GroupRide.laneRange.lowerBound - shift > -hw && GroupRide.laneRange.upperBound - shift < hw, "\(roadClass)")
    }
    #expect((2.5...3.0).contains(RoadClass.pass.halfWidth) && (1.75...2.25).contains(RoadClass.lane.halfWidth))
    // A village widens a lane to a street with kerbs.
    let hawthorn = try #require(world.roads.first { $0.name == "Market Lane" })
    #expect(hawthorn.halfWidth(at: 5) == RoadClass.country.halfWidth && hawthorn.halfWidth(at: hawthorn.lengthM / 2) == RoadClass.lane.halfWidth)
  }

  @Test func theMarshLiesBelowTheBoardwalk() throws {
    let road = try #require(world.roads.first { $0.name == "Saltmarsh Lane" })
    let deck = try #require(road.surfaces.first { $0.surface == .boardwalk })
    let i = Int((deck.startM + deck.endM) / 2 / Route.spacing)
    let a = road.samples[i], b = road.samples[i + 1]
    let length = hypot(b.x - a.x, b.y - a.y), rx = (b.y - a.y) / length, ry = -(b.x - a.x) / length
    #expect(world.height(x: a.x + rx * 4, y: a.y + ry * 4) < a.elevationM - 0.6)
    #expect(world.nearestRoad(x: a.x + rx * 4, y: a.y + ry * 4)?.surface == .boardwalk)
  }

  @Test func thePortfolioHasARouteForEveryTaste() {
    let routes = RouteLibrary.all
    #expect(routes.count >= 22)
    #expect(routes.contains { $0.lengthM < 6000 }, "a crit")
    #expect(routes.contains { $0.lengthM > 80_000 }, "an epic")
    for style in RouteStyle.allCases { #expect(routes.filter { $0.style == style }.count >= 4, "\(style)") }
    // Each signature road is on at least one route.
    let ridden = Set(routes.flatMap(\.traversals).map { world.roads[$0.road].name })
    for name in ["Chapel Wall", "Fort Street", "The Promenade", "Beacon Road", "Col du Vent, north side", "Cobbler's Wall", "Mill Dyke"] {
      #expect(ridden.contains(name), "\(name)")
    }
  }

  @Test func easyRidesHaveThreeFlatLoops() throws {
    // Recovery and endurance rides are offered three routes without a wall.
    #expect(RouteLibrary.aeolia.filter { !RouteWorkout.hasWall($0) }.count >= 3)
    // Along the Ring Canal, down Sluice Road and home on the South Dyke: never the same road twice.
    let ring = try #require(RouteLibrary.route(id: "polder-ring"))
    #expect(ring.traversals.map { world.roads[$0.road].name } == ["Canal Road", "Sluice Road", "South Dyke"])
  }

  static func steepest(_ road: Road) -> Double {
    zip(road.samples, road.samples.dropFirst()).map { abs($1.elevationM - $0.elevationM) / Route.spacing }.max() ?? 0
  }

  static func headings(_ road: Road) -> [Double] {
    zip(road.samples, road.samples.dropFirst()).map { atan2($1.y - $0.y, $1.x - $0.x) }
  }

  /// Radius in metres of the tightest bend, over 30 m chords.
  static func tightestBend(_ road: Road) -> Double {
    let s = road.samples
    return (3..<(s.count - 3)).map { i in
      let turn = abs(remainder(atan2(s[i + 3].y - s[i].y, s[i + 3].x - s[i].x) - atan2(s[i].y - s[i - 3].y, s[i].x - s[i - 3].x),
                               2 * .pi))
      return turn > 1e-4 ? 30 / turn : .infinity
    }.min() ?? .infinity
  }
}
