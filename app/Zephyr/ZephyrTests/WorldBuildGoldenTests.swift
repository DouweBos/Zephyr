import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The WorldLink bytes the app streams for Aeolia, written for the Rust ride engine's `meshes` crate to match
/// (spec/composites/ride-engine.md): hello, every model and the land cover, then tiles chosen to cover each kind of
/// ground and scenery. TEST_RUNNER_ZEPHYR_WRITE_GOLDENS=1 rewrites `ride-engine/tests/golden/meshes/`; otherwise each
/// test checks the committed file.
@Suite(.serialized)
struct WorldBuildGoldenTests {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../ride-engine/tests/golden/meshes").standardized

    /// Level 0 tiles over a market town, a harbour's finish, the windmills' polder, the lighthouse, the vineyards'
    /// chapel, the saltmarsh boardwalk, the heath, the dunes, the cable-stayed bridge, the Stelvio's pass and a glacier,
    /// the Ventoux's summit, Bourg d'Oisans, the Koppenberg and Aeolia's river bridges; then coarser ones.
    static let keys: [TileKey] = [
        (0, 0, -10), (0, 2, -35), (0, -37, 12), (0, 26, -30), (0, 7, -17), (0, -31, -26), (0, 0, 18), (0, -28, 30),
        (0, 46, -7), (0, -8, 108), (0, -10, 110), (0, 73, 58), (0, 60, -11), (0, -43, -46), (0, -1, -11), (0, 44, 20),
        (1, 3, -10), (1, -6, 108), (2, 0, -3), (3, 0, -1), (3, -1, 6)
    ].map { TileKey(level: $0.0, x: $0.1, y: $0.2) }

    @Test func models() throws {
        var data = WorldLink.hello()
        WorldLink.models.forEach { data += $0 }
        data += WorldLink.landCover()
        try Self.check("models", data)
    }

    @Test func tiles() throws {
        var data = Data()
        for key in Self.keys { data += WorldLink.tile(TerrainTiles.build(key)) }
        try Self.check("tiles", data)
    }

    static var writing: Bool { ProcessInfo.processInfo.environment["ZEPHYR_WRITE_GOLDENS"] == "1" }

    static func check(_ name: String, _ data: Data) throws {
        let file = folder.appendingPathComponent("\(name).zwl")
        if writing {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file)
            try gzip(["-9", "-n", "-f", file.path])
            return
        }
        let unzip = Process(), pipe = Pipe()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        unzip.arguments = ["-dc", file.path + ".gz"]
        unzip.standardOutput = pipe
        try unzip.run()
        let committed = pipe.fileHandleForReading.readDataToEndOfFile()
        unzip.waitUntilExit()
        #expect(committed == data, "\(name).zwl.gz is stale: rerun with TEST_RUNNER_ZEPHYR_WRITE_GOLDENS=1")
    }

    static func gzip(_ arguments: [String]) throws {
        let gzip = Process()
        gzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        gzip.arguments = arguments
        try gzip.run()
        gzip.waitUntilExit()
        #expect(gzip.terminationStatus == 0)
    }
}
