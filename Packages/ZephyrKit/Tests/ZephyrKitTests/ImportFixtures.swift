import Foundation
import Synchronization
@testable import ZephyrKit

/// Recorded OpenFreeMap and terrain tiles round the Mur de Huy, and two GPX files written for the tests: a loop
/// given as route points without heights, and an out-and-back up the Mur as a jittery track with barometer heights.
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
