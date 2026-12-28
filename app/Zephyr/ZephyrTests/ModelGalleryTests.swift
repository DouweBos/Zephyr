import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The app's models on their own, outside the world: `build/snapshots/models/models.zwl.gz` (the models message alone)
/// for Zephyr World's gallery (world/scenes/gallery.tscn).
@MainActor
@Suite(.serialized)
struct ModelGalleryTests {
    static let folder = SnapshotWriter.folder.deletingLastPathComponent().appendingPathComponent("models")

    @Test func theGalleryNamesEveryKind() throws {
        // gallery.gd labels models by SceneryKind's raw value; its list must follow the enum's order.
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../world/scripts/gallery.gd")
        let text = try String(contentsOf: script.standardized, encoding: .utf8)
        let line = try #require(text.split(separator: "\n").first { $0.hasPrefix("const KINDS := [") })
        let names = line.split(separator: "[")[1].split(separator: "]")[0].split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        #expect(names == SceneryKind.allCases.map { "\($0)" })
    }

    /// The models message alone, as a ride sends it when Zephyr World connects, under a clear midday: a few MB, so it's
    /// always written.
    @Test func modelsRecording() throws {
        var data = WorldLink.hello()
        WorldLink.models.forEach { data += $0 }
        let midday = try #require(WorldLinkTests.atmospheres.first { $0.0 == "midday" })
        data += WorldLink.atmosphere(midday.1)
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let file = Self.folder.appendingPathComponent("models.zwl")
        try data.write(to: file)
        let gzip = Process()
        gzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        gzip.arguments = ["-1", "-f", file.path]
        try gzip.run()
        gzip.waitUntilExit()
        #expect(gzip.terminationStatus == 0)
    }
}
