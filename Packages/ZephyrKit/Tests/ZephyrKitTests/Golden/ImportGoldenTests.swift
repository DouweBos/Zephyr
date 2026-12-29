import Foundation
import Testing
@testable import ZephyrKit

/// The GPX import as Swift runs it over the recorded tiles, written for the Rust world crate's parity tests
/// (`ride-engine/crates/world/tests/parity/import.rs`): parsing, tile decoding, routing and built islands.
@Suite(.serialized)
struct ImportGoldenTests {
  static let tracks = ["loop", "out-and-back", "hairpins"]

  @Test func tracksAndTiles() throws {
    var gpx: [String: Any] = [:]
    for name in Self.tracks {
      let track = try ImportFixtures.gpx(name)
      let line = track.resampled()
      gpx[name] = ["name": track.name ?? NSNull(), "count": track.points.count, "hasElevation": track.hasElevation,
                   "lengthM": track.lengthM, "isLoop": track.isLoop, "id": IslandBuilder.id(for: track),
                   "x": line.map(\.x), "y": line.map(\.y), "h": line.map { $0.h ?? .nan }.map { $0.isNaN ? NSNull() : $0 as Any }]
    }
    let tiles = ImportFixtures.folder.appendingPathComponent("tiles")
    var vector: [String: Any] = [:], terrain: [String: Any] = [:]
    for path in try Self.files(in: tiles.appendingPathComponent("openfreemap")) {
      let vt = try VectorTile(Data(contentsOf: tiles.appendingPathComponent("openfreemap/\(path)")))
      var layers: [String: Any] = [:]
      for (name, layer) in vt.layers {
        let points: [(x: Double, y: Double)] = layer.features.flatMap { $0.geometry.flatMap { $0 } }
        let classes: [String] = layer.features.compactMap { $0.string("class") }
        var sumX = 0.0, sumY = 0.0, tags = 0, kinds = 0
        for p in points { sumX += p.x; sumY += p.y }
        for f in layer.features { tags += f.tags.count; kinds += f.kind.rawValue }
        let summary: [String: Any] = ["extent": layer.extent, "features": layer.features.count, "points": points.count,
                                      "sumX": sumX, "sumY": sumY, "tags": tags, "kinds": kinds,
                                      "classes": classes.sorted().joined(separator: ",")]
        layers[name] = summary
      }
      vector[path] = layers
    }
    for path in try Self.files(in: tiles.appendingPathComponent("terrarium")) {
      let parts = path.dropLast(4).split(separator: "/").compactMap { Int($0) }
      let tile = MapTile(z: parts[0], x: parts[1], y: parts[2])
      let t = try TerrainTile(tile, png: Data(contentsOf: tiles.appendingPathComponent("terrarium/\(path)")))
      var heights: [Any] = []
      for v in stride(from: 0.0, through: 1.0, by: 0.125) {
        for u in stride(from: 0.0, through: 1.0, by: 0.125) {
          let ll = tile.latLon(u: u, v: v)
          heights.append(t.height(lat: ll.lat, lon: ll.lon) ?? NSNull())
        }
      }
      terrain[path] = ["size": t.size, "heights": heights]
    }
    try WorldGolden.check("import-tiles", ["gpx": gpx, "vector": vector, "terrain": terrain])
  }

  @Test func names() throws {
    var languages: [Any] = []
    for lat in stride(from: 36.0, through: 54.0, by: 1.5) {
      for lon in stride(from: -9.0, through: 15.0, by: 1.5) { languages.append(ClimbNames.Language.at(lat: lat, lon: lon).rawValue) }
    }
    let places = ["Bellaire", "Ahin", "Le Tilleul", "La Redoute", "Les Forges", "L'Aiguille", "Évian", "Kemmel", "Muur",
                  "Il Poggio", "Gli Alberi", "El Port", "Els Prats", "O Porto", "As Neves", "Kirchberg", "Box"]
    var climbs: [String: Any] = [:]
    for language in ClimbNames.Language.allCases { climbs[language.rawValue] = places.map { language.climb(to: $0) } }
    let peaks = [ClimbNames.Feature(name: "Col du Test", x: 100, y: 100)]
    let towns = [ClimbNames.Feature(name: "Ereffe", x: 2000, y: 0), ClimbNames.Feature(name: "Le Tilleul", x: -1500, y: 300)]
    let tops: [(x: Double, y: Double)] = [(0, 0), (120, 80), (1900, 50), (2100, -40), (-1400, 200), (9000, 9000)]
    let named = ClimbNames.climbs(tops: tops, peaks: peaks, places: towns, language: .french)
    try WorldGolden.check("import-names", ["languages": languages, "climbs": climbs, "named": named.map { $0 ?? NSNull() as Any },
                                           "routes": [ClimbNames.route(startingFrom: "Huy", isLoop: true),
                                                      ClimbNames.route(startingFrom: "Huy", isLoop: false),
                                                      ClimbNames.route(startingFrom: nil, isLoop: true)]])
  }

  @Test func islands() async throws {
    var built: [String: Any] = [:]
    for name in Self.tracks {
      let log = Log()
      let island = try await ImportFixtures.builder().build(ImportFixtures.gpx(name), name: name) { log.add($0) }
      built[name] = try Self.island(island, progress: log.all)
    }
    let drawn = try ImportFixtures.drawn("builder-loop")
    let island = try await ImportFixtures.builder().build(drawn.track(name: ""), name: "Drawn", plan: drawn.plan(name: " Huy "))
    built["drawn"] = try Self.island(island, progress: [])
    try WorldGolden.check("import-islands", built)
  }

  @Test func routing() async throws {
    let drawn = try ImportFixtures.drawn("builder-loop")
    var out: [String: Any] = ["drawn": ["lat": drawn.line.map(\.lat), "lon": drawn.line.map(\.lon), "drawnM": drawn.drawnM,
                                        "lapM": drawn.lapM, "resampled": drawn.resampled.count, "canBuild": drawn.canBuild]]
    let frame = GeoFrame(lat: RoadRouterTests.corner.lat, lon: RoadRouterTests.corner.lon), lines = try RoadRouterTests.lines()
    out["graph"] = [(0.0, 0.0), (0.5, 0.0), (2.0, 0.0), (2.0, 3.0)].map { join, side in
      let g = RoadGraph(frame: frame, lines: lines, joinM: join, sideJoinM: side)
      return ["deadEnds": g.deadEnds.count, "nodes": g.nodes.count, "edges": g.edges.map(\.count).reduce(0, +)]
    }
    let router = RoadRouterTests.router()
    var legs: [Any] = []
    let stops = [(8430, 5519, 0.4, 0.4, 8431, 5520, 0.6, 0.6), (8430, 5519, 0.7, 0.7, 8431, 5519, 0.3, 0.8),
                 (8431, 5519, 0.3, 0.8, 8431, 5520, 0.3, 0.3), (8431, 5520, 0.3, 0.3, 8430, 5519, 0.7, 0.7)]
    for (x0, y0, u0, v0, x1, y1, u1, v1) in stops {
      let leg = try await router.route(from: RoadRouterTests.point(x0, y0, u: u0, v: v0), to: RoadRouterTests.point(x1, y1, u: u1, v: v1))
      legs.append(["lat": leg.points.map(\.lat), "lon": leg.points.map(\.lon), "lengthM": leg.lengthM])
    }
    out["legs"] = legs
    let snapped = try await router.snap(RoadRouterTests.point(8430, 5520, u: 0.5, v: 0.3))
    out["snap"] = [snapped.lat, snapped.lon]
    let heights = try await router.heights(drawn.resampled)
    out["heights"] = heights
    out["lapGainM"] = drawn.lapGainM(heights: heights)
    out["profileM"] = drawn.profile(heights: heights)?.lengthM ?? NSNull()
    out["tilesUsed"] = await router.tilesUsed
    try WorldGolden.check("import-routing", out)
  }

  /// A built island's file with its packed grids unpacked, as compressors differ byte for byte.
  static func island(_ island: ImportedClimb, progress: [IslandBuilder.Progress]) throws -> [String: Any] {
    var file = try #require(JSONSerialization.jsonObject(with: island.json) as? [String: Any])
    var grid = try #require(file["grid"] as? [String: Any]), cover = try #require(file["cover"] as? [String: Any])
    grid["decimetres"] = try #require(ClimbData.inflate(grid["decimetres"] as? String ?? "")).base64EncodedString()
    cover["classes"] = try #require(ClimbData.inflate(cover["classes"] as? String ?? "")).base64EncodedString()
    file["grid"] = grid
    file["cover"] = cover
    file["progress"] = progress.map { [$0.phase.rawValue, $0.fraction] as [Any] }
    return file
  }

  static func files(in folder: URL) throws -> [String] {
    let base = folder.standardizedFileURL.path + "/"
    let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    return all.filter { !$0.hasDirectoryPath }.map { $0.standardizedFileURL.path.replacingOccurrences(of: base, with: "") }.sorted()
  }
}

private final class Log: @unchecked Sendable {
  private let lock = NSLock()
  private var log: [IslandBuilder.Progress] = []
  var all: [IslandBuilder.Progress] { lock.withLock { log } }
  func add(_ p: IslandBuilder.Progress) { lock.withLock { log.append(p) } }
}
