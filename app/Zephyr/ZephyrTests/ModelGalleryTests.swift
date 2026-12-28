import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The app's models on their own, outside the world, in `build/snapshots/models/`: `models.zwl.gz` (the models message
/// alone) for Zephyr World's gallery (world/scenes/gallery.tscn), and with TEST_RUNNER_ZEPHYR_MODELS set, each model and
/// level of detail as `.usdz` (Quick Look) and `.glb` (Blender).
@MainActor
@Suite(.serialized)
struct ModelGalleryTests {
    static let folder = SnapshotWriter.folder.deletingLastPathComponent().appendingPathComponent("models")

    /// TEST_RUNNER_ZEPHYR_MODELS=1 exports every scenery model; a comma-separated list of kinds (`house,windmill`) just
    /// those. The riders, about 120 MB each, only when the list names `rider`.
    static let exports: [String]? = ProcessInfo.processInfo.environment["ZEPHYR_MODELS"].map {
        $0 == "1" ? [] : $0.split(separator: ",").map(String.init)
    }

    /// Every model sent to Zephyr World, then the lighter ones the app builds for further off, then the riders.
    static var catalogue: [ExportModel] {
        var out: [ExportModel] = []
        for (kind, variants) in WorldLink.modelSets {
            for (v, model) in variants.enumerated() { out.append(ExportModel(name: "\(kind)-\(v)", scenery: model)) }
        }
        let lods: [(String, [SceneryMeshes])] = [
            ("broadleaf-%d-mid", Scenery.broadleafMid), ("broadleaf-%d-far", [Scenery.broadleafFar]),
            ("conifer-%d-mid", Scenery.conifersMid), ("conifer-%d-far", [Scenery.coniferFar]), ("shrub-%d-mid", Scenery.shrubsMid),
            ("poplar-%d-mid", [Scenery.poplarMid]), ("poplar-%d-far", [Scenery.poplarFar]), ("rock-%d-far", Scenery.rocksFar)
        ]
        for (format, variants) in lods {
            for (v, model) in variants.enumerated() { out.append(ExportModel(name: String(format: format, v), scenery: model)) }
        }
        return out.filter { !$0.parts.isEmpty }
    }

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

    @Test func everyModelHasGeometry() {
        let models = Self.catalogue
        #expect(models.count >= WorldLink.models.count)
        for model in models {
            for part in model.parts {
                #expect(part.mesh.indices.count % 3 == 0 && part.mesh.indices.allSatisfy { Int($0) < part.mesh.positions.count }, "\(model.name)")
            }
        }
    }

    @Test(.enabled(if: exports != nil)) func exportModels() throws {
        let only = Self.exports ?? []
        let wanted = { (name: String) in only.isEmpty || only.contains { name.hasPrefix("\($0)-") } }
        var models = Self.catalogue.filter { wanted($0.name) }
        for build in RiderLook.Build.allCases where only.contains("rider") {
            models.append(ExportModel(name: "rider-\(build)", rider: RiderAvatar(kit: RiderAvatar.Kit(build: build))))
        }
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        var counts = "model\ttriangles\tvertices\n"
        for model in models {
            try ModelExport.usdz(model, to: Self.folder.appendingPathComponent("\(model.name).usdz"))
            try ModelExport.glb(model).write(to: Self.folder.appendingPathComponent("\(model.name).glb"))
            counts += "\(model.name)\t\(model.triangles)\t\(model.vertices)\n"
        }
        try counts.write(to: Self.folder.appendingPathComponent("counts.tsv"), atomically: true, encoding: .utf8)
        #expect(!models.isEmpty)
    }
}
