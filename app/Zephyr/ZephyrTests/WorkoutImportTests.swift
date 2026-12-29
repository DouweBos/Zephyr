import AppKit
import Foundation
import SwiftUI
import Testing
import UniformTypeIdentifiers
import ZephyrKit
@testable import Zephyr

/// Importing a workout file into Your workouts: the preview, saving, editing in the builder, and the preview rendered
/// to `build/snapshots/import/` for a Zwift and a FIT file (ZephyrKit's fixtures).
@MainActor
struct WorkoutImportTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../Packages/ZephyrKit/Tests/Fixtures/WorkoutImport").standardized

    @Test func anImportedWorkoutSavesEditsAndSyncsLikeABuiltOne() throws {
        let app = AppSession.mock()
        let model = WorkoutImportModel(try app.training.importWorkout(from: Self.fixtures.appendingPathComponent("intervals.fit")))
        #expect(model.name == "FIT over-unders" && model.canSave && !model.imported.notes.isEmpty)
        model.rename("  ")
        #expect(!model.canSave)
        model.rename("Saturday over-unders")
        model.setNotes("From my coach")
        app.training.saveCustomWorkout(model.workout)

        let saved = try #require(app.training.customWorkout(id: model.id))
        #expect(saved.name == "Saturday over-unders" && saved.notes == "From my coach")
        #expect(app.training.customTemplates.contains { $0.id == model.id })
        #expect(WorkoutLibrary.template(id: model.id) != nil)
        // Its over-unders recover free (an open target), so the builder spells the set out rather than one block.
        let builder = WorkoutBuilderModel(editing: saved)
        #expect(!builder.isNew && builder.blocks.count == 15)
        #expect(builder.template?.durationSec(for: .indoor) == saved.template?.durationSec(for: .indoor))

        let zwift = WorkoutImportModel(try app.training.importWorkout(from: Self.fixtures.appendingPathComponent("every-block.zwo")))
        app.training.saveCustomWorkout(zwift.workout)
        let sets = WorkoutBuilderModel(editing: try #require(app.training.customWorkout(id: zwift.id)))
        #expect(sets.blocks.contains { $0.kind == .intervals && $0.repeats == 5 && $0.offDurationSec == 60 })
    }

    @Test func unreadableFilesSayWhy() throws {
        let app = AppSession.mock()
        #expect(throws: WorkoutImportError.notCycling(fileName: "running.zwo", sport: "running")) {
            try app.training.importWorkout(from: Self.fixtures.appendingPathComponent("running.zwo"))
        }
        #expect(throws: WorkoutFileError.self) {
            try app.training.importWorkout(from: Self.fixtures.appendingPathComponent("missing.zwo"))
        }
        #expect(UTType.workoutFiles.map { $0.preferredFilenameExtension } == ["zwo", "erg", "mrc", "fit"])
    }

    @Test func theImportPreviewRendersForZwiftAndFIT() throws {
        let app = AppSession.mock()
        for (file, name) in [("every-block.zwo", "import-zwo"), ("intervals.fit", "import-fit")] {
            let model = WorkoutImportModel(try app.training.importWorkout(from: Self.fixtures.appendingPathComponent(file)))
            try render(WorkoutImportSheet(model: model).environment(app), name: "\(name)-mac", size: CGSize(width: 720, height: 1300))
            try render(WorkoutImportSheet(model: model).environment(app), name: "\(name)-iphone", size: CGSize(width: 390, height: 1300))
        }
    }

    private func render(_ view: some View, name: String, size: CGSize) throws {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "import")
    }
}
