import Foundation
import Testing
@testable import ZephyrKit

/// The level as tiles by hash: the shape of `/api/world/manifest`, `/api/world/tiles/<hash>` and `/api/world/packs/<id>`.
struct WorldTilesAPITests {
  private let hash = String(repeating: "ab", count: 32)

  @Test func theManifestIsPublicAndSkippedWhenUnchanged() async throws {
    let stub = StubTransport()
    stub.responses["GET /api/world/manifest"] = (200, #"{"version":3,"level":"aeolia","publishedAt":"2027-01-02T10:00:00Z","files":{"level.json":"\#(hash)"}}"#)
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: stub) { nil }
    let fetched = try #require(try await api.worldManifest())
    #expect(fetched.head == WorldManifestHead(version: 3, level: "aeolia", publishedAt: "2027-01-02T10:00:00Z"))
    #expect(stub.requests[0].value(forHTTPHeaderField: "Authorization") == nil)
    _ = try await api.worldManifest(version: 2)
    #expect(stub.requests[1].url?.query == "v=2")
    stub.responses["GET /api/world/manifest"] = (304, "")
    #expect(try await api.worldManifest(etag: "\"v3\"") == nil)
    #expect(stub.requests[2].value(forHTTPHeaderField: "If-None-Match") == "\"v3\"")
  }

  @Test func aTileComesByItsHashWithItsStatus() async throws {
    let stub = StubTransport()
    stub.responses["GET /api/world/tiles/\(hash)"] = (200, "ground")
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: stub) { nil }
    let tile = try await api.worldTile(hash: hash)
    #expect(tile.status == 200 && tile.data == Data("ground".utf8))
    #expect(try await api.worldTile(hash: String(repeating: "0", count: 64)).status == 404)
  }

  @Test func aPackComesByItsIdWithItsStatus() async throws {
    let stub = StubTransport()
    stub.responses["GET /api/world/packs/\(hash)"] = (200, "packed")
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: stub) { nil }
    let pack = try await api.worldPack(id: hash)
    #expect(pack.status == 200 && pack.data == Data("packed".utf8))
    #expect(stub.requests[0].value(forHTTPHeaderField: "Authorization") == nil)
  }
}
