import Foundation

/// The manifest's head: which published version of the level it is (spec/composites/world-tiles.md).
nonisolated public struct WorldManifestHead: Decodable, Hashable, Sendable {
  public let version: Int
  public let level: String
  public let publishedAt: String
}

extension ZephyrAPI {
  /// The level's manifest, current or a given `version`, as JSON for the ride engine; nil when the current one still
  /// matches `etag`.
  public func worldManifest(version: Int? = nil, etag: String? = nil) async throws -> (data: Data, head: WorldManifestHead, etag: String?)? {
    var request = try await request("GET", version.map { "api/world/manifest?v=\($0)" } ?? "api/world/manifest", authenticated: false)
    if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
    let (data, response) = try await transport.send(request)
    if response.statusCode == 304 { return nil }
    guard (200..<300).contains(response.statusCode) else { throw APIError.server(status: response.statusCode, code: "world_manifest") }
    return (data, try JSONDecoder().decode(WorldManifestHead.self, from: data), response.value(forHTTPHeaderField: "ETag"))
  }

  /// One level file by the SHA-256 of its bytes, with the status the engine judges it by.
  public func worldTile(hash: String) async throws -> (data: Data, status: Int) {
    var request = try await request("GET", "api/world/tiles/\(hash)", authenticated: false)
    request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
    let (data, response) = try await transport.send(request)
    return (data, response.statusCode)
  }

  /// One pack of level files by its id, gzipped as published, with its status.
  public func worldPack(id: String) async throws -> (data: Data, status: Int) {
    var request = try await request("GET", "api/world/packs/\(id)", authenticated: false)
    request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
    let (data, response) = try await transport.send(request)
    return (data, response.statusCode)
  }
}
