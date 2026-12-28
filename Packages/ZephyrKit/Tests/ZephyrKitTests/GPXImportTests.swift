import Foundation
import Testing
@testable import ZephyrKit

struct GPXImportTests {
  @Test func aLoopReadsItsRoutePointsAndName() throws {
    let loop = try ImportFixtures.gpx("loop")
    #expect(loop.name == "Huy loop")
    #expect(loop.points.count > 50)
    #expect(!loop.hasElevation)
    #expect(loop.isLoop)
    #expect((2500...3500).contains(loop.lengthM))
  }

  @Test func aTrackReadsItsHeightsAndSmoothsThemEveryTenMetres() throws {
    let track = try ImportFixtures.gpx("out-and-back")
    #expect(track.name == "Mur de Huy")
    #expect(track.hasElevation)
    let line = track.resampled()
    let steps = zip(line, line.dropFirst()).map { a, b in hypot(b.x - a.x, b.y - a.y) }
    // Evenly along the way: a chord across a bend is a little shorter.
    #expect(steps.allSatisfy { $0 <= 10.5 })
    #expect(steps.reduce(0, +) / Double(steps.count) > 9.5)
    // The spike on the way up is spread thin by the smoothing; the terrain takes it out later.
    let raw = track.points.compactMap(\.elevationM), smoothed = line.compactMap(\.h)
    #expect(smoothed.count == line.count)
    #expect(smoothed.max()! < raw.max()! - 50)
  }

  @Test func filesThatArentRoutesAreRefused() {
    #expect(throws: GPXError.unreadable) { try GPXTrack(Data("not a gpx".utf8)) }
    #expect(throws: GPXError.unreadable) { try GPXTrack(Data("<gpx><trk><trkseg><trkpt lat=\"50\" lon=\"5\"/></trkseg></trk></gpx>".utf8)) }
    let short = "<gpx><trk><trkseg><trkpt lat=\"50\" lon=\"5\"/><trkpt lat=\"50.001\" lon=\"5\"/></trkseg></trk></gpx>"
    #expect(throws: GPXError.tooShort) { try GPXTrack(Data(short.utf8)).validated() }
  }

  @Test func vectorTilesDecodeTheirRoadsBuildingsAndCover() throws {
    let data = try Data(contentsOf: ImportFixtures.folder.appendingPathComponent("tiles/openfreemap/14/8430/5519.pbf"))
    let tile = try VectorTile(data)
    let roads = try #require(tile["transportation"])
    #expect(roads.extent == 4096)
    #expect(roads.features.contains { $0.kind == .line && $0.string("class") == "minor" })
    #expect(try #require(tile["building"]).features.contains { $0.kind == .polygon && $0.geometry[0].count >= 4 })
    #expect(tile["place"]?.features.contains { $0.string("name") == "Huy" } == true)
    #expect(tile["landcover"] != nil || tile["landuse"] != nil)
  }

  @Test func terrainTilesDecodeToHeights() throws {
    let tile = MapTile(z: 12, x: 2107, y: 1379)
    let png = try Data(contentsOf: ImportFixtures.folder.appendingPathComponent("tiles/terrarium/12/2107/1379.png"))
    let terrain = try TerrainTile(tile, png: png)
    #expect(terrain.size == 256)
    // The Meuse at Huy runs at about 70 m; the Sarte above the Mur is about 200 m.
    let river = try #require(terrain.height(lat: 50.5205, lon: 5.2372))
    let sarte = try #require(terrain.height(lat: 50.5135, lon: 5.2500))
    #expect((55...90).contains(river))
    #expect((170...240).contains(sarte))
    #expect(terrain.height(lat: 40, lon: 5) == nil)
  }
}
