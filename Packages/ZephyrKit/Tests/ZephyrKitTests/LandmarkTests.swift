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
    #expect(Landmark.aeolia.filter { $0.kind == .windmill }.count == 7, "the Seven Mills")
    #expect(Landmark.aeolia.count == LandmarkLayout.plan.count, "every planned landmark found its road")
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
      #expect(abs(banner.spanM - hit.halfWidth) < 0.5, "\(banner.name)")
    }
  }

  @Test func climbBannersMarkTheFootAndTop() throws {
    for name in ["Chapel Wall", "Fort Street", "Beacon Hill"] {
      let foot = try #require(Landmark.aeolia.first { $0.name == name })
      let top = try #require(Landmark.aeolia.first { $0.name == "\(name) top" })
      #expect(world.height(x: top.x, y: top.y) - world.height(x: foot.x, y: foot.y) > 40, "\(name)")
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
}
