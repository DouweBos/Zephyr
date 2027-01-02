// Mocks/MockWorldTiles.swift
// Zephyr
//
// The world's tiles as the mock serves them: the checkout's level as a published manifest (version 1, every file
// hashed once a launch) and each file by its hash, on the same paths as the Worker (spec/composites/world-tiles.md).

import Foundation
import RideEngineC
import Synchronization
import ZephyrKit

nonisolated final class MockWorldTiles: HTTPTransport, @unchecked Sendable {
    static let shared = MockWorldTiles()

    private let published = Mutex<(manifest: Data, paths: [String: String])?>(nil)

    /// The checkout's level, hashed the first time it's asked for.
    private func manifest() -> (manifest: Data, paths: [String: String])? {
        published.withLock { published in
            if let published { return published }
            guard let level = WorldResources.levelDirectory, let text = ride_tiles_manifest_of(level.path, 1) else { return nil }
            let data = Data(String(cString: text).utf8)
            let files = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["files"] as? [String: String] ?? [:]
            let answer = (data, Dictionary(files.map { ($1, level.appendingPathComponent($0).path) }, uniquingKeysWith: { a, _ in a }))
            published = answer
            return answer
        }
    }

    /// The answer when `request` is for the world's manifest or a tile; nil for any other path.
    func answer(_ request: URLRequest) -> (Data, HTTPURLResponse)? {
        guard let url = request.url, url.path.hasPrefix("/api/world/manifest") || url.path.hasPrefix("/api/world/tiles/") else { return nil }
        let respond = { (status: Int, body: Data, headers: [String: String]) in
            (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }
        guard let published = manifest() else { return respond(404, Data(#"{"error":"not_found"}"#.utf8), [:]) }
        if url.path == "/api/world/manifest" {
            if request.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"" { return respond(304, Data(), ["ETag": "\"v1\""]) }
            return respond(200, published.manifest, ["ETag": "\"v1\"", "Content-Type": "application/json"])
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
