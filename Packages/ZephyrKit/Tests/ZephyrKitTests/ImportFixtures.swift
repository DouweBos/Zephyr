import Foundation
import Synchronization
@testable import ZephyrKit

/// Recorded OpenFreeMap and terrain tiles round the Mur de Huy and the Alpe d'Huez's first five lacets (with the
/// zoom-14 terrain there as the truth), GPX files written for the tests (a loop given as route points without heights,
/// an out-and-back up the Mur as a jittery track with barometer heights, and the lacets as routed by the builder) and
/// an 18 km loop drawn in the route builder.
enum ImportFixtures {
  static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Fixtures/GPXImport")

  static func gpx(_ name: String) throws -> GPXTrack {
    try GPXTrack(Data(contentsOf: folder.appendingPathComponent("\(name).gpx")))
  }

  /// A builder over the recorded tiles, with a narrow margin so a handful of tiles covers the island.
  static func builder(_ transport: FixtureTransport = FixtureTransport(), cache: URL? = nil) -> IslandBuilder {
    var builder = IslandBuilder(source: MapTileSource(transport: transport, cache: cache))
    builder.options.marginM = 300
    builder.options.coverZoom = 14
    return builder
  }

  /// A route drawn in the builder, its legs as the router found them: `builder-loop` is four points round Huy whose
  /// second and fourth snapped up side roads, so their legs ride out and straight back.
  static func drawn(_ name: String) throws -> DrawnRoute {
    struct File: Decodable { let shape: String, waypoints: [[Double]], legs: [[[Double]]] }
    let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: folder.appendingPathComponent("\(name).json")))
    func leg(_ points: [[Double]]) -> RoadRouter.Leg {
      let pts = points.map { RoadRouter.Point(lat: $0[0], lon: $0[1]) }, frame = GeoFrame(lat: pts[0].lat, lon: pts[0].lon)
      let xy = pts.map { frame.xy(lat: $0.lat, lon: $0.lon) }
      return RoadRouter.Leg(points: pts, lengthM: zip(xy, xy.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) })
    }
    var drawn = DrawnRoute()
    drawn.shape = DrawnRoute.Shape(rawValue: file.shape) ?? .outAndBack
    drawn.start(at: RoadRouter.Point(lat: file.waypoints[0][0], lon: file.waypoints[0][1]))
    let legs = file.legs.map(leg)
    for l in drawn.shape == .loop ? legs.dropLast() : legs[...] { drawn.add(l) }
    if drawn.shape == .loop { drawn.close(with: legs.last) }
    return drawn
  }

  static func build(_ name: String) async throws -> ImportedClimb {
    try await builder().build(gpx(name), name: name)
  }
}

/// Serves the recorded tiles by URL, 404 for anything else, and remembers what was asked for.
final class FixtureTransport: HTTPTransport {
  private let asked = Mutex<[URL]>([])
  var requests: [URL] { asked.withLock { $0 } }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    guard let url = request.url else { throw URLError(.badURL) }
    asked.withLock { $0.append(url) }
    let tiles = ImportFixtures.folder.appendingPathComponent("tiles")
    let parts = url.pathComponents.suffix(3)
    let file: URL = switch url.host {
    case "tiles.openfreemap.org" where url.path == "/planet": tiles.appendingPathComponent("planet.json")
    case "tiles.openfreemap.org": tiles.appendingPathComponent("openfreemap/" + parts.joined(separator: "/"))
    default: tiles.appendingPathComponent("terrarium/" + parts.joined(separator: "/"))
    }
    let data = try? Data(contentsOf: file)
    let response = HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!
    return (data ?? Data(), response)
  }
}
