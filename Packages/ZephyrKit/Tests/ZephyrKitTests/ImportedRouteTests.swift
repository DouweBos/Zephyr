import Foundation
import Testing
@testable import ZephyrKit

/// A world with both test routes moored off Aeolia, built once: worlds take seconds to build.
private enum ImportedWorld {
  static let built = Task {
    let climbs = [try await ImportFixtures.build("out-and-back").climb, try await ImportFixtures.build("loop").climb]
    let world = await Task.detached { WorldMap(imported: climbs) }.value
    return (climbs: climbs, world: world)
  }
}

struct ImportedRouteTests {
  init() {
    TestCatalog.load()
    TestRoutes.install()
  }

  @Test func importedIslandsAreMooredClearOfEverythingElse() async throws {
    let (climbs, world) = try await ImportedWorld.built.value
    let imported = world.islands.filter(\.climb.isImported)
    #expect(imported.map(\.id) == climbs.map(\.id))
    #expect(world.islands.count == WorldMap.aeolia.islands.count + 2)
    for island in imported {
      // Out in the sea beyond Aeolia and the classic climbs, north still up, no bridge.
      #expect(island.maxY < AeoliaLand.extent.minY)
      for other in world.islands where other.id != island.id {
        let apart = island.maxX < other.minX || other.maxX < island.minX || island.maxY < other.minY || other.maxY < island.minY
        #expect(apart, "\(island.id) overlaps \(other.id)")
      }
      #expect(!world.roads.contains { $0.to == island.footJunction && $0.from != island.footJunction })
      let road = island.road
      #expect(road.map(\.elevationM).min()! >= ClimbIsland.mooringFloorM - 0.01)
      // The ground under the road is the island's own, standing out of the sea.
      let mid = road[road.count / 2]
      #expect(abs(world.terrain(x: mid.x, y: mid.y) - mid.elevationM) < 25)
      #expect(world.island(x: mid.x, y: mid.y)?.id == island.id)
    }
  }

  @Test func aLoopRidesRoundAndAnOutAndBackRidesThereAndBack() async throws {
    let (climbs, world) = try await ImportedWorld.built.value
    let routes = ImportedRoutes.all(in: world)
    #expect(routes.map(\.id) == climbs.map(\.id))
    let out = try #require(routes.first), loop = try #require(routes.last)
    let outRoad = try #require(world.roads.first { $0.from == world.islands.first { $0.id == out.id }!.footJunction })
    #expect(out.isLoop && loop.isLoop)
    #expect(abs(out.lengthM - 2 * outRoad.lengthM) < 30)
    #expect(out.traversals.count == 2 && loop.traversals.count == 1)
    #expect(out.style == .alpine || out.style == .hills)
    // Its climb is a timed segment, met on the way up.
    #expect(out.segments.contains { $0.segment.kind == .climb && $0.segment.id == "\(out.id)-climb-1" && $0.segment.name == "Mur de Huy" })
    #expect(!out.climbs.isEmpty)
  }

  @Test func todaysWorkoutCanBeMatchedToAnImportedRoute() async throws {
    let (climbs, world) = try await ImportedWorld.built.value
    let physics = RidePhysics(riderKg: 75)
    let hard = try #require(WorkoutLibrary.templates(in: .threshold).first)
    let easy = try #require(WorkoutLibrary.templates(in: .recovery).first)
    let flat = try #require(TestRoutes.route(id: "polder-ring"))
    let imported = try #require(ImportedRoutes.all(in: world).first)
    // Hard intervals go up the Mur rather than round the polders; an easy spin stays on the flat.
    #expect(RouteWorkout.best(for: hard, ftp: 250, physics: physics, routes: [flat, imported])?.route.id == imported.id)
    #expect(RouteWorkout.best(for: easy, ftp: 250, physics: physics, routes: [flat, imported])?.route.id == flat.id)
  }

  @Test func theImportedClimbGetsItsLandmarks() async throws {
    let (climbs, world) = try await ImportedWorld.built.value
    let marks = LandmarkLayout.place(on: world)
    let island = world.islands.first { $0.climb.isImported }!
    #expect(marks.contains { $0.kind == .climbBanner && island.contains(x: $0.x, y: $0.y) })
  }
}
