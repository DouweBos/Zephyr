// Mocks/MockWorldTiles.swift
// Zephyr
//
// The world's tiles as the mock serves them: the checkout's level as a published manifest (version 1, every file
// hashed once a launch), each file by its hash and each pack by its id, packed as asked for, on the same paths as the
// Worker (spec/composites/world-tiles.md).

import Foundation
import RideEngineC
import Synchronization
import ZephyrKit

nonisolated final class MockWorldTiles: HTTPTransport, @unchecked Sendable {
    static let shared = MockWorldTiles()

    private struct Published {
        var manifest: Data
        var level: URL
        /// Each hash to its file's path.
        var paths: [String: String]
        /// Each pack's id to its members' level paths, one a line.
        var packs: [String: String]
    }

    private let published = Mutex<Published?>(nil)

    /// The checkout's level, hashed the first time it's asked for.
    private func manifest() -> Published? {
        published.withLock { published in
            if let published { return published }
            guard let level = WorldResources.levelDirectory, let text = ride_tiles_manifest_of(level.path, 1) else { return nil }
            let data = Data(String(cString: text).utf8)
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let files = json?["files"] as? [String: String] ?? [:]
            let packs = (json?["packs"] as? [String: [[Any]]] ?? [:]).mapValues { $0.compactMap { $0.first as? String }.joined(separator: "\n") }
            let answer = Published(manifest: data, level: level,
                                   paths: Dictionary(files.map { ($1, level.appendingPathComponent($0).path) }, uniquingKeysWith: { a, _ in a }),
                                   packs: packs)
            published = answer
            return answer
        }
    }

    /// A pack's bytes, gzipped by the engine as the publish script packs them.
    private func pack(_ members: String, in level: URL) -> Data? {
        var bytes: UnsafePointer<UInt8>?
        let length = ride_tiles_pack_of(level.path, members, &bytes)
        guard length > 0, let bytes else { return nil }
        return Data(bytes: bytes, count: length)
    }

    /// The answer when `request` is for the world's manifest, a tile or a pack; nil for any other path.
    func answer(_ request: URLRequest) -> (Data, HTTPURLResponse)? {
        guard let url = request.url, ["/api/world/manifest", "/api/world/tiles/", "/api/world/packs/"].contains(where: url.path.hasPrefix) else {
            return nil
        }
        let respond = { (status: Int, body: Data, headers: [String: String]) in
            (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }
        guard let published = manifest() else { return respond(404, Data(#"{"error":"not_found"}"#.utf8), [:]) }
        if url.path == "/api/world/manifest" {
            if request.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"" { return respond(304, Data(), ["ETag": "\"v1\""]) }
            return respond(200, published.manifest, ["ETag": "\"v1\"", "Content-Type": "application/json"])
        }
        if url.path.hasPrefix("/api/world/packs/") {
            guard let members = published.packs[url.lastPathComponent], let bytes = pack(members, in: published.level) else {
                return respond(404, Data(#"{"error":"not_found"}"#.utf8), [:])
            }
            return respond(200, bytes, ["Content-Type": "application/octet-stream"])
        }
        guard let path = published.paths[url.lastPathComponent], let bytes = FileManager.default.contents(atPath: path) else {
            return respond(404, Data(#"{"error":"not_found"}"#.utf8), [:])
        }
        return respond(200, bytes, ["Content-Type": "application/octet-stream"])
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if UserDefaults.standard.bool(forKey: "ZephyrMockOffline") { throw URLError(.notConnectedToInternet) }
        guard let answer = answer(request) else { throw URLError(.unsupportedURL) }
        return answer
    }
}
