import AppKit
import Foundation
import SwiftUI
import Testing
import UniformTypeIdentifiers
import ZephyrKit
@testable import Zephyr

/// Importing a workout file into Your workouts, read by the backend: the preview, saving, editing in the builder, and the preview rendered
/// to `build/snapshots/import/` for a Zwift and a FIT file (ZephyrKit's fixtures).
@MainActor
struct WorkoutImportTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../Packages/ZephyrKit/Tests/Fixtures/WorkoutImport").standardized

    @Test func anImportedWorkoutSavesEditsAndSyncsLikeABuiltOne() async throws {
        let app = AppSession.mock()
        let model = WorkoutImportModel(try await app.training.importWorkout(from: Self.fixtures.appendingPathComponent("intervals.fit")))
        #expect(model.name == "FIT over-unders" && model.canSave && !model.imported.notes.isEmpty)
        model.rename("  ")
        #expect(!model.canSave)
        model.rename("Saturday over-unders")
        model.setNotes("From my coach")
        await app.training.saveCustomWorkout(model.workout)

        let saved = try #require(app.training.customWorkout(id: model.id))
        #expect(saved.name == "Saturday over-unders" && saved.notes == "From my coach")
        #expect(app.training.customTemplates.contains { $0.id == model.id })
        #expect(WorkoutLibrary.template(id: model.id) != nil)
        // Its over-unders recover free (an open target), so the builder spells the set out rather than one block.
        let builder = WorkoutBuilderModel(editing: saved)
        await builder.refreshPreview(app.training)
        #expect(!builder.isNew && builder.blocks.count == 15)
        #expect(builder.template?.durationSec(for: .indoor) == saved.template?.durationSec(for: .indoor))

        let zwift = WorkoutImportModel(try await app.training.importWorkout(from: Self.fixtures.appendingPathComponent("every-block.zwo")))
        await app.training.saveCustomWorkout(zwift.workout)
        let sets = WorkoutBuilderModel(editing: try #require(app.training.customWorkout(id: zwift.id)))
        await sets.refreshPreview(app.training)
        #expect(sets.blocks.contains { $0.kind == .intervals && $0.repeats == 5 && $0.offDurationSec == 60 })
    }

    @Test func unreadableFilesSayWhy() async throws {
        let app = AppSession.mock()
        await #expect(throws: WorkoutFileError.refused("“running.zwo” is a running workout; Zephyr imports cycling workouts.")) {
            try await app.training.importWorkout(from: Self.fixtures.appendingPathComponent("running.zwo"))
        }
        await #expect(throws: WorkoutFileError.unreadable(fileName: "missing.zwo")) {
            try await app.training.importWorkout(from: Self.fixtures.appendingPathComponent("missing.zwo"))
        }
        #expect(UTType.workoutFiles.map { $0.preferredFilenameExtension } == ["zwo", "erg", "mrc", "fit"])
    }

    @Test func savingOpensTheBuilderOnlyWhenOpenStepsWereAdjusted() async throws {
        let app = AppSession.mock()
        // intervals.fit has a step until lap, given 5 min: the builder opens on the saved workout to set it.
        let fit = WorkoutImportModel(try await app.training.importWorkout(from: Self.fixtures.appendingPathComponent("intervals.fit")))
        await app.training.saveCustomWorkout(fit.workout)
        let builder = try #require(fit.builderAfterSave(fit.workout))
        #expect(builder.id == fit.id && !builder.isNew)
        // A Zwift file is all timed: saving is the end of it, though some of it wasn't kept as written.
        let zwift = WorkoutImportModel(try await app.training.importWorkout(from: Self.fixtures.appendingPathComponent("every-block.zwo")))
        #expect(!zwift.imported.notes.isEmpty && zwift.builderAfterSave(zwift.workout) == nil)
    }

    @Test func aWorkoutFileOpenedWithZephyrOpensItsImport() async throws {
        let app = AppSession.mock()
        await app.handleOpenURL(Self.fixtures.appendingPathComponent("every-block.zwo"))
        #expect(app.openedWorkoutFile?.imported.name == "Every block & more")
        app.closeWorkoutFile()
        #expect(app.openedWorkoutFile == nil)
        await app.handleOpenURL(Self.fixtures.appendingPathComponent("running.zwo"))
        #expect(app.openedWorkoutFile == nil && app.toast?.contains("running workout") == true)
        let signedOut = AppSession.mock(signedIn: false)
        await signedOut.handleOpenURL(Self.fixtures.appendingPathComponent("every-block.zwo"))
        #expect(signedOut.openedWorkoutFile == nil && signedOut.showsSignIn)
        // Finder's Open With and the iPhone's share sheet offer Zephyr for every kind it imports.
        let types = try #require(Bundle.main.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]])
        let declared = types.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }
        #expect(declared == UTType.workoutFiles.map(\.identifier))
        #expect(types.allSatisfy { $0["CFBundleTypeRole"] as? String == "Viewer" && $0["LSHandlerRank"] as? String == "Alternate" })
    }

    @Test func theImportPreviewRendersForZwiftAndFIT() async throws {
        let app = AppSession.mock()
        for (file, name) in [("every-block.zwo", "import-zwo"), ("intervals.fit", "import-fit")] {
            let model = WorkoutImportModel(try await app.training.importWorkout(from: Self.fixtures.appendingPathComponent(file)))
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
