import Foundation
import Testing
@testable import ZephyrKit

/// The landmarks spec/composites/aeolia-world-design.md places: clear of the roads, on land, the boats afloat and the
/// banners across their roads.
struct LandmarkTests {
  private let world = WorldMap.aeolia

  @Test func everyRegionHasItsLandmark() {
    let kinds = Set(Landmark.aeolia.map(\.kind))
    #expect(kinds == Set(Landmark.Kind.allCases))
    #expect(Landmark.aeolia.filter { $0.kind == .windmill && $0.name.hasSuffix("of the Seven Mills") }.count == 7)
    #expect(Landmark.aeolia.filter { $0.kind == .windmill }.count > 7, "lone mills at polder corners too")
    let segmentMarks = world.segments.reduce(0) { $0 + LandmarkLayout.marks(for: $1, on: world).count }
    #expect(Landmark.aeolia.count == LandmarkLayout.plan.count + segmentMarks, "every planned landmark found its road")
  }

  @Test func buildingsStandClearOfTheRoadsOnDryGround() {
    for mark in Landmark.aeolia where mark.kind.footprintM > 0 {
      for road in world.roads {
        let nearest = road.samples.map { hypot($0.x - mark.x, $0.y - mark.y) }.min() ?? .infinity
        #expect(nearest > mark.kind.footprintM + road.halfWidth, "\(mark.name) is on \(road.name)")
      }
      #expect(world.terrain(x: mark.x, y: mark.y) > 1, "\(mark.name) is in the sea")
    }
  }

  @Test func boatsFloatInTheHarbours() throws {
    for boat in Landmark.aeolia where boat.kind == .boat {
      #expect(world.terrain(x: boat.x, y: boat.y) < IslandTerrain.seaLevel - 1, "\(boat.name) is aground")
      let town = try #require(["havenmouth", "quay", "north-bay"].compactMap(world.junction).map { hypot($0.x - boat.x, $0.y - boat.y) }.min())
      #expect(town < 800, "\(boat.name) is out at sea")
    }
  }

  @Test func bannersSpanTheirRoad() throws {
    for banner in Landmark.aeolia where banner.kind.spansRoad {
      let hit = try #require(world.nearestRoad(x: banner.x, y: banner.y))
      #expect(hit.distanceM < 0.5, "\(banner.name)")
      // A sector's lines span the sector's own width where the road narrows to it, just past the line.
      let isLine = banner.kind == .startLine || banner.kind == .finishLine
      let road = world.roads[hit.road], near = road.samples.indices.min {
        hypot(road.samples[$0].x - banner.x, road.samples[$0].y - banner.y) < hypot(road.samples[$1].x - banner.x, road.samples[$1].y - banner.y)
      } ?? 0
      let widths = isLine ? [-5.0, 0, 5].map { road.halfWidth(at: Double(near) * Route.spacing + $0) } : [hit.halfWidth]
      #expect(widths.contains { abs(banner.spanM - $0) < 0.5 }, "\(banner.name) \(banner.spanM) vs \(widths)")
    }
  }

  @Test func climbBannersMarkTheFootAndTop() throws {
    for name in ["Chapel Wall", "Fort Street", "Beacon Hill", "Col du Vent, north side", "Mont Ventoux"] {
      let foot = try #require(Landmark.aeolia.first { $0.name == name && $0.kind == .climbBanner })
      let top = try #require(Landmark.aeolia.first { $0.name == "\(name) finish" && $0.kind == .climbBanner })
      #expect(world.height(x: top.x, y: top.y) - world.height(x: foot.x, y: foot.y) > 40, "\(name)")
    }
    #expect(Landmark.aeolia.filter { $0.kind == .sprintBanner }.count == 2 * world.segments.filter {
      $0.kind == .sprint && !$0.id.hasSuffix("-reverse")
    }.count, "an arch at both ends of every sprint")
  }

  @Test func boardsCountDownToEachFinishBesideTheRoad() throws {
    for segment in world.segments {
      let boards = LandmarkLayout.marks(for: segment, on: world).filter { $0.kind == .segmentBoard }
      #expect(!boards.isEmpty || segment.lengthM < 250, "\(segment.name)")
      // Sprints count the last 200 and 100 m; the 100 m board is theirs alone.
      #expect(boards.contains { $0.metresToGo == 100 } == (segment.kind == .sprint), "\(segment.name)")
      for board in boards {
        let finish = LandmarkLayout.mark(.finishLine, "", road: world.roads[segment.road], metres: segment.endM,
                                         forward: segment.forward, side: 0)
        // Its distance from the finish line along the road (closer as the crow flies round hairpins), in the verge.
        #expect(hypot(board.x - finish.x, board.y - finish.y) < Double(board.metresToGo) + 10, "\(board.name)")
        let hit = try #require(world.nearestRoad(x: board.x, y: board.y))
        #expect(hit.distanceM > hit.halfWidth && hit.distanceM < hit.halfWidth + 3, "\(board.name)")
      }
    }
  }
}

/// The towns spec/composites/aeolia-world-design.md describes: harbours, the market town, villages and hamlets.
struct TownTests {
  private let world = WorldMap.aeolia

  @Test func everyTownIsAJunctionAndTheHarboursAreOnTheSea() throws {
    for town in Town.aeolia {
      let junction = try #require(world.junction(town.junction), "\(town.junction)")
      if town.kind == .harbour { #expect(junction.elevationM < 6, "\(junction.name)") }
    }
    #expect(Set(Town.aeolia.map(\.kind)) == Set(Town.Kind.allCases))
    #expect(Set(Town.aeolia.map(\.junction)).count == Town.aeolia.count)
  }

  @Test func townCoresDontRunTogether() throws {
    for town in Town.aeolia where town.coreM > 0 {
      let junction = try #require(world.junction(town.junction))
      for other in Town.aeolia where other.junction != town.junction && other.coreM > 0 {
        let o = try #require(world.junction(other.junction))
        #expect(hypot(o.x - junction.x, o.y - junction.y) > town.coreM, "\(town.junction) runs into \(other.junction)")
      }
    }
  }

  @Test func terracedStreetsLieOnRoads() throws {
    #expect(Town.aeoliaStreets.map(\.road).contains("The Promenade"))
    for street in Town.aeoliaStreets {
      #expect(world.roads.contains { $0.name == street.road }, "\(street.road)")
      #expect(street.from >= 0 && street.from < street.to && street.to <= 1, "\(street.road)")
      #expect([-1, 0, 1].contains(street.side), "\(street.road)")
    }
  }
}
