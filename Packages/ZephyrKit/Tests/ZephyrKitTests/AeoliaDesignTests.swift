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
    let polder = try #require(world.roads.first { $0.name == "Mill Road" })
    #expect(Self.tightestBend(polder) < 40)
    // Between its corners a polder road runs dead straight.
    let headings = Self.headings(polder)
    let straight = zip(headings, headings.dropFirst()).filter { abs(remainder($1 - $0, 2 * .pi)) < 0.002 }.count
    #expect(Double(straight) > Double(headings.count) * 0.8)
  }

  @Test func thePortfolioHasARouteForEveryTaste() {
    let routes = RouteLibrary.all
    #expect(routes.count >= 22)
    #expect(routes.contains { $0.lengthM < 6000 }, "a crit")
    #expect(routes.contains { $0.lengthM > 80_000 }, "an epic")
    for style in RouteStyle.allCases { #expect(routes.filter { $0.style == style }.count >= 4, "\(style)") }
    // Each signature road is on at least one route.
    let ridden = Set(routes.flatMap(\.traversals).map { world.roads[$0.road].name })
    for name in ["Chapel Wall", "Fort Street", "The Promenade", "Beacon Road", "Col du Vent, north side", "Canal Road"] {
      #expect(ridden.contains(name), "\(name)")
    }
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
