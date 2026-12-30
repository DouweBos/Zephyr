import Foundation
import Testing
@testable import ZephyrKit

/// Aeolia's west as spec/composites/aeolia-world-design.md draws it: country of its own kinds round an indented coast,
/// Newland Polder the one flat piece, and climbs, sprints and routes that tie it to the old island.
struct AeoliaWestTests {
  private let land = AeoliaLand.shared
  private let world = WorldMap.aeolia

  private func route(_ id: String) throws -> Route { try #require(RouteLibrary.route(id: id)) }
  private func segment(_ id: String, on route: String) throws -> RouteSegment {
    try #require(try self.route(route).segments.first { $0.segment.id == id })
  }

  @Test func eachPartOfTheWestHasItsOwnGround() {
    // Polder, heath headland, high dunes, the Old Isle's meadows and wood, the cove's marsh.
    let places: [(AeoliaDesign.Biome, Double, Double)] = [
      (.polder, -15.0, -6.5), (.heath, -22.6, -3.6), (.dunes, -21.8, 4.0), (.meadow, -14.5, 2.8), (.forest, -18.0, 3.9),
      (.marsh, -17.95, -8.5),
    ]
    for (biome, x, y) in places { #expect(land.biome(biome, x: x * 1000, y: y * 1000) > 0.5, "\(biome) at \(x), \(y)") }
    #expect(abs(IslandTerrain.height(x: -15_000, y: -6_500) - 1) < 1.5)
    #expect(IslandTerrain.height(x: -22_400, y: -2_350) > 220)
    #expect(IslandTerrain.height(x: -18_300, y: 4_050) > 150)
  }

  @Test func newlandPolderIsOnePieceNotTheWholeWest() {
    // Of the land west of the old sea dyke, polder is well under half.
    var landCells = 0, polder = 0
    for x in stride(from: -23_500.0, through: -11_500, by: 250) {
      for y in stride(from: -9_500.0, through: 9_500, by: 250) where IslandTerrain.height(x: x, y: y) > IslandTerrain.seaLevel {
        landCells += 1
        if land.biome(.polder, x: x, y: y) > 0.5 { polder += 1 }
      }
    }
    #expect(landCells > 1000 && Double(polder) / Double(landCells) < 0.35, "\(polder) of \(landCells)")
  }

  @Test func theWestCoastIsIndentedWithIsletsOffIt() {
    func sea(_ x: Double, _ y: Double) -> Bool { IslandTerrain.height(x: x * 1000, y: y * 1000) < IslandTerrain.seaLevel }
    // The Cove behind Cove Point, Seal Bay and the North Hook lagoon cut into the land.
    #expect(sea(-19.4, -8.4) && sea(-21.4, 0.9) && !sea(-20.0, -6.6) && !sea(-20.0, 1.0))
    // Gull Head's cliffs: high ground a few hundred metres from the sea.
    #expect(IslandTerrain.height(x: -23_300, y: -2_400) > 120)
    // The Gannets stand out of the sea off the headland, Tern Isle off North Hook, joined by its causeway only.
    #expect(IslandTerrain.height(x: -24_150, y: -3_250) > 10 && sea(-23.85, -3.25))
    #expect(!sea(-18.45, 9.3) && sea(-18.4, 8.3) && sea(-19.4, 8.6))
    for t in stride(from: 0.1, through: 0.9, by: 0.1) { #expect(!sea(-19.6 + 0.9 * t, 7.7 + 1.25 * t), "causeway at \(t)") }
  }

  @Test func theWestsClimbsAndSprints() throws {
    let gull = try segment("gull-head", on: "gull-head").segment
    #expect(gull.kind == .climb && gull.lengthM > 6_000 && gull.gainM > 220 && gull.averageGrade > 0.035)
    let isle = try segment("isle-hill", on: "isle-circuit").segment
    #expect(isle.kind == .climb && isle.lengthM > 1_700 && isle.averageGrade > 0.05)
    for (id, route) in [("westgate-sprint", "newland-ring"), ("cove-sprint", "outer-dyke")] {
      let s = try segment(id, on: route).segment
      #expect(s.kind == .sprint && abs(s.lengthM - 300) < 30 && abs(s.averageGrade) < 0.01, "\(id)")
    }
    let straight = try #require(world.roads.first { $0.name == "Westgate Road" })
    #expect(straight.lengthM > 3_000 && AeoliaDesignTests.steepest(straight) < 0.02)
  }

  @Test func theWestsRoutesComeInEveryLength() throws {
    let ring = try route("newland-ring"), dyke = try route("outer-dyke")
    #expect(abs(ring.lengthM - 21_500) < 1_500 && ring.gainM < 30 && ring.style == .flats)
    #expect(abs(dyke.lengthM - 24_500) < 1_500 && dyke.gainM < 90 && dyke.style == .flats)
    #expect(try route("gull-head").lengthM < 25_000)
    #expect(try route("old-isle").lengthM > 25_000)
    #expect(try route("isle-circuit").lengthM > 45_000)
    let tour = try route("grand-tour")
    #expect(tour.lengthM > 80_000 && tour.lengthM < 90_000)
    // The longer ones link with the old island, starting from its junctions.
    let old = Set(["sea-sluice", "dyke-gate", "north-dyke", "saltpans"])
    for id in ["newland-ring", "outer-dyke", "isle-circuit", "tern-isle", "grand-tour"] {
      let plan = try #require(RouteLibrary.plans.first { $0.id == id })
      #expect(!old.isDisjoint(with: plan.stops), "\(id)")
    }
    #expect(try #require(RouteLibrary.plans.first { $0.id == "tern-isle" }).stops.contains("tern-isle"))
  }
}

