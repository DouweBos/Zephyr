import Foundation
import Testing
@testable import ZephyrKit

/// Stacked switchbacks lie closer together than one zoom-12 terrain pixel, so a road with hairpins also takes the
/// zoom-13 terrain along it: recorded round the first five lacets of the Alpe d'Huez.
struct HairpinTerrainTests {
  @Test func hairpinsTakeTheFinerTerrainAlongTheRoad() async throws {
    let lacets = try ImportFixtures.gpx("hairpins"), mur = try ImportFixtures.gpx("out-and-back")
    func hairpins(_ track: GPXTrack) -> Int {
      let line = IslandBuilder.outbound(track.resampled(smoothingM: 0), isLoop: track.isLoop).line
      let points = IslandBuilder.hairpins(line.map { ($0.x, $0.y) })
      // Neighbouring points of one bend count once.
      return zip(points, points.dropFirst()).filter { $1 - $0 > 3 }.count + (points.isEmpty ? 0 : 1)
    }
    #expect(hairpins(lacets) == 5)
    #expect(hairpins(mur) == 0)

    let fine = FixtureTransport(), plain = FixtureTransport()
    let built = try await ImportFixtures.builder(fine).build(lacets, name: nil)
    _ = try await ImportFixtures.builder(plain).build(mur, name: nil)
    func zooms(_ t: FixtureTransport) -> Set<String> {
      Set(t.requests.filter { $0.pathExtension == "png" }.map { $0.pathComponents.suffix(3).first ?? "" })
    }
    #expect(zooms(fine) == ["12", "13"])
    #expect(zooms(plain) == ["12"])

    // The road's profile through the lacets follows the zoom-14 terrain more closely than zoom 12 alone does.
    var coarse = ImportFixtures.builder()
    coarse.options.hairpinZoom = coarse.options.terrainZoom
    let rough = try await coarse.build(lacets, name: nil)
    let truth = try Self.zoom14(lacets.frame)
    let road = built.climb.road.map { (x: $0.x, y: $0.y) }
    let expected = IslandBuilder.terrainHeights(road.map { truth.height(x: $0.x, y: $0.y) })
    func error(_ climb: ClimbData) -> Double {
      zip(climb.road, expected).map { abs($0.elevationM - $1) }.reduce(0, +) / Double(expected.count)
    }
    #expect(built.climb.road.count == rough.climb.road.count)
    #expect(error(built.climb) < error(rough.climb) * 0.85)
    // And the ground under the road with it.
    func ground(_ climb: ClimbData) -> Double {
      climb.road.map { abs((climb.height(x: $0.x, y: $0.y) ?? 0) - (truth.height(x: $0.x, y: $0.y) ?? 0)) }.reduce(0, +) / Double(climb.road.count)
    }
    #expect(ground(built.climb) < ground(rough.climb))
  }

  /// The zoom-14 terrain recorded along the lacets, as the truth the finer profile is held to.
  static func zoom14(_ frame: GeoFrame) throws -> TerrainSampler {
    let folder = ImportFixtures.folder.appendingPathComponent("tiles/terrarium/14")
    var tiles: [MapTile: TerrainTile] = [:]
    for x in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
      for y in try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(x).path) {
        let tile = MapTile(z: 14, x: Int(x)!, y: Int(y.replacingOccurrences(of: ".png", with: ""))!)
        tiles[tile] = try TerrainTile(tile, png: Data(contentsOf: folder.appendingPathComponent(x).appendingPathComponent(y)))
      }
    }
    return TerrainSampler(frame: frame, tiles: tiles, zoom: 14)
  }
}
