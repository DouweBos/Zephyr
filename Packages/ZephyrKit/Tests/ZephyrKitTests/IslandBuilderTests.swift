import Foundation
import Testing
@testable import ZephyrKit

struct IslandBuilderTests {
  @Test func theIslandHasValidGroundRoundItsRoad() async throws {
    let built = try await ImportFixtures.build("loop")
    let climb = built.climb
    #expect(climb.isImported && climb.isLoop)
    #expect(climb.name == "Huy loop" && climb.side == "from Huy")
    #expect(climb.road.count > 250)
    let b = climb.bounds
    for s in climb.road {
      #expect(s.x > b.minX + 250 && s.x < b.maxX - 250 && s.y > b.minY + 250 && s.y < b.maxY - 250)
      // The ground under the road is the road's own height, give or take the surface model's walls and trees.
      let ground = try #require(climb.height(x: s.x, y: s.y))
      #expect(abs(ground - s.elevationM) < 25)
    }
    #expect((60...260).contains(climb.road.map(\.elevationM).min()!))
    #expect(climb.attribution == MapTileSource.attribution)
  }

  @Test func theRoadSnapsToTheMappedRoadsAndCarriesTheirClass() async throws {
    let track = try ImportFixtures.gpx("out-and-back")
    let built = try await ImportFixtures.builder().build(track, name: "Mur")
    let map = try mapFeatures(track.frame)
    func offRoad(_ p: (x: Double, y: Double)) -> Double {
      map.segments.map { s in
        let ex = s.bx - s.ax, ey = s.by - s.ay, t = min(1, max(0, ((p.x - s.ax) * ex + (p.y - s.ay) * ey) / max(1e-9, ex * ex + ey * ey)))
        return hypot(p.x - s.ax - ex * t, p.y - s.ay - ey * t)
      }.min() ?? .infinity
    }
    let gpx = track.resampled().map { offRoad(($0.x, $0.y)) }
    let island = built.climb.road.map { offRoad(($0.x, $0.y)) }
    // The GPS jitter of a few metres is gone: the island's road lies on the map's.
    #expect(island.reduce(0, +) / Double(island.count) < 1.5)
    #expect(island.reduce(0, +) / Double(island.count) < gpx.reduce(0, +) / Double(gpx.count) / 2)
    #expect(built.climb.roadClass == .lane)
  }

  @Test func anOutAndBackKeepsItsWayOutAndALoopStaysALoop() async throws {
    let out = try await ImportFixtures.build("out-and-back")
    let loop = try await ImportFixtures.build("loop")
    #expect(!out.climb.isLoop)
    // The way up, not up and back down on top of itself.
    #expect((800...1050).contains(Double(out.climb.road.count) * Route.spacing))
    #expect(out.climb.road.last!.elevationM - out.climb.road[0].elevationM > 70)
    #expect(loop.climb.isLoop)
  }

  @Test func theFilesHeightsAreLevelledOntoTheTerrain() async throws {
    let built = try await ImportFixtures.build("out-and-back")
    // The barometer read 37 m high, with a 180 m spike: the road follows the terrain instead.
    for s in built.climb.road {
      let ground = try #require(built.climb.height(x: s.x, y: s.y))
      #expect(abs(ground - s.elevationM) < 15)
    }
  }

  @Test func climbsAreFoundByGradient() async throws {
    let built = try await ImportFixtures.build("out-and-back")
    let climbs = ImportedClimbs.detect(built.climb.road)
    let mur = try #require(climbs.first)
    #expect(climbs.count == 1)
    #expect(mur.lengthM >= 700)
    #expect((0.08...0.13).contains(mur.averageGrade))
    // Flat or gentle roads have none.
    let flat = (0..<200).map { RoadSample(x: Double($0) * 10, y: 0, elevationM: Double($0) * 0.2) }
    #expect(ImportedClimbs.detect(flat).isEmpty)
  }

  @Test func tilesAreDownloadedOnceAndKept() async throws {
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-tiles-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: cache) }
    let first = FixtureTransport(), again = FixtureTransport()
    let a = try await ImportFixtures.builder(first, cache: cache).build(ImportFixtures.gpx("loop"), name: "Loop")
    let b = try await ImportFixtures.builder(again, cache: cache).build(ImportFixtures.gpx("loop"), name: "Loop")
    // Two zoom-12 terrain tiles, and one at zoom 13 along the road for the loop's two hairpins.
    #expect(first.requests.filter { $0.pathExtension == "png" }.count == 3)
    #expect(first.requests.allSatisfy { $0.host == "tiles.openfreemap.org" || $0.host == "s3.amazonaws.com" })
    // Only the tile index is asked for again: OpenFreeMap re-cuts the planet under a new path each week.
    #expect(again.requests.map(\.path) == ["/planet"])
    #expect(a.json == b.json)
  }

  @Test func theIslandFileReadsBackAsTheSameClimb() async throws {
    let built = try await ImportFixtures.build("loop")
    let read = try #require(ClimbData.read(built.json))
    #expect(read.id == built.climb.id && read.id.hasPrefix("gpx-"))
    #expect(read.road == built.climb.road)
    #expect(read.isLoop && read.isImported && read.roadClass == built.climb.roadClass)
    #expect(read.height(x: 100, y: 100) == built.climb.height(x: 100, y: 100))
  }

  @Test func progressRunsFromTheMapToAFinishedIsland() async throws {
    let seen = ProgressLog()
    _ = try await ImportFixtures.builder().build(ImportFixtures.gpx("loop"), name: "Loop") { seen.add($0) }
    let log = seen.all
    #expect(log.first?.phase == .map)
    #expect(log.contains { $0.phase == .terrain })
    #expect(log.last == IslandBuilder.Progress(phase: .shaping, fraction: 1))
  }

  private func mapFeatures(_ frame: GeoFrame) throws -> MapFeatures {
    var roads: [MapTile: VectorTile] = [:]
    for (x, y) in [(8430, 5519), (8430, 5520), (8431, 5519), (8431, 5520)] {
      let url = ImportFixtures.folder.appendingPathComponent("tiles/openfreemap/14/\(x)/\(y).pbf")
      roads[MapTile(z: 14, x: x, y: y)] = try VectorTile(Data(contentsOf: url))
    }
    return MapFeatures(frame: frame, roads: roads, covers: [:])
  }
}

private final class ProgressLog: @unchecked Sendable {
  private let lock = NSLock()
  private var log: [IslandBuilder.Progress] = []
  var all: [IslandBuilder.Progress] { lock.withLock { log } }
  func add(_ p: IslandBuilder.Progress) { lock.withLock { log.append(p) } }
}
