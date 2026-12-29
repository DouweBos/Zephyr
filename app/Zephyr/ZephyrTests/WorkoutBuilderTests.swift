import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The workout builder in the app: saving and syncing a workout, swapping it into the plan, riding and sending it.
@MainActor
struct WorkoutBuilderTests {
    private func vo2(_ app: AppSession) -> CustomWorkout {
        let model = WorkoutBuilderModel()
        model.rename("VO2 fives")
        model.update(model.blocks[1].id) { $0.durationSec = 300; $0.power = 1.12; $0.repeats = 5; $0.cue = "Seated, smooth" }
        app.training.saveCustomWorkout(model.workout)
        return model.workout
    }

    @Test func theBuilderEditsBlocksAndKeepsTheirOrder() throws {
        let model = WorkoutBuilderModel()
        #expect(!model.canSave, "a workout needs a name")
        model.rename("Mine")
        #expect(model.canSave)
        model.add(.freeRide)
        #expect(model.blocks.map(\.kind) == [.warmup, .intervals, .freeRide, .cooldown], "new work goes before the cool-down")
        let free = model.blocks[2].id
        model.move(free, by: -1)
        #expect(model.blocks[1].id == free && !model.canMove(model.blocks[0].id, by: -1))
        model.update(model.blocks[2].id) { $0.power = 9; $0.repeats = 0 }
        #expect(model.blocks[2].power == 3.0 && model.blocks[2].repeats == 1, "steppers can't make a block unrideable")
        model.remove(free)
        #expect(model.notation.hasPrefix("wu10@45-70 1x(") == false && model.blocks.count == 3)
        #expect(WorkoutBuilderModel.durationStep(55, up: true) == 60 && WorkoutBuilderModel.durationStep(60, up: false) == 55)
        #expect(WorkoutBuilderModel.durationStep(300, up: true) == 360 && WorkoutBuilderModel.durationStep(300, up: false) == 285)
    }

    @Test func aSetBlockAddsAndRemovesStepsAndARampIsABlock() throws {
        let model = WorkoutBuilderModel()
        model.add(.set)
        model.add(.ramp)
        #expect(model.blocks.map(\.kind) == [.warmup, .intervals, .set, .ramp, .cooldown])
        let set = model.blocks[2].id
        model.addStep(to: set)
        #expect(model.blocks[2].steps.count == 6 && model.blocks[2].steps[5].power == 0.50, "a new step copies the last")
        for step in model.blocks[2].steps.dropFirst(2) { model.removeStep(step.id, from: set) }
        #expect(model.blocks[2].steps.count == WorkoutBuilderModel.minSetSteps)
        model.removeStep(model.blocks[2].steps[0].id, from: set)
        #expect(model.blocks[2].steps.count == 2, "a set keeps two steps")
        model.update(set) { $0.steps[0].power = 9; $0.steps[1].durationSec = 0 }
        #expect(model.blocks[2].steps[0].power == 3.0 && model.blocks[2].steps[1].durationSec == 5)
        #expect(model.notation.contains("ramp5@70-100"))
        // Over-unders saved and opened again come back as one set block.
        let saved = CustomWorkout(name: "Over-unders", notation: "wu10 3x(2@95, 1@105, 2@95, 1@105, 4@50) cd8")
        #expect(WorkoutBuilderModel(editing: saved).blocks.map(\.kind) == [.warmup, .set, .cooldown])
    }

    @Test func aSavedWorkoutSyncsAndComesBackFromAnotherDevice() throws {
        let app = AppSession.mock()
        let workout = vo2(app)
        #expect(app.training.customTemplates.first?.category == .vo2max)
        #expect(WorkoutLibrary.template(id: workout.id)?.name == "VO2 fives")
        let record = try #require(app.training.records(changedSince: .distantPast).first { $0.id == workout.id })
        #expect(record.kind == .customWorkout && !record.deleted)
        // Another device: the record arrives, then its tombstone.
        let other = AppSession.mock()
        let sent = Date(timeIntervalSince1970: (Date.now.timeIntervalSince1970 - 30).rounded())
        try other.training.apply([SyncRecord(kind: .customWorkout, id: workout.id, updatedAt: sent, payload: JSONValue(encoding: workout))])
        #expect(other.training.customWorkout(id: workout.id)?.notation == workout.notation)
        #expect(!other.training.records(changedSince: sent).contains { $0.id == workout.id }, "not echoed back")
        other.training.apply([SyncRecord(kind: .customWorkout, id: workout.id, updatedAt: .now, deleted: true, payload: .null)])
        #expect(other.training.customWorkout(id: workout.id) == nil)
    }

    @Test func swappingFromASessionCarriesTheLoadAndDeletingPutsThePlanBack() throws {
        let app = AppSession.mock()
        let workout = vo2(app)
        let template = try #require(workout.template)
        let session = try #require(app.training.upcoming.first { $0.kind.isRide && !$0.isKey })
        let preview = try #require(app.training.swapPreview(template, for: session))
        #expect(preview.planned.tss == session.plannedTSS && preview.replacement.isKey)
        app.training.swap(session, for: template)
        let swapped = try #require(app.training.session(id: session.id))
        #expect(swapped.rideTemplate == template && swapped.swap?.kind == .custom && swapped.isKey)
        #expect(swapped.plannedTSS == template.tss(for: session.kind.variant ?? .indoor))
        // Editing it re-scores the session; deleting it puts the planned ride back.
        let model = WorkoutBuilderModel(editing: workout)
        model.update(model.blocks[1].id) { $0.repeats = 6 }
        app.training.saveCustomWorkout(model.workout)
        #expect((app.training.session(id: session.id)?.plannedTSS ?? 0) > swapped.plannedTSS)
        app.training.deleteCustomWorkout(id: workout.id)
        let back = try #require(app.training.session(id: session.id))
        #expect(back.kind == session.kind && back.plannedTSS == session.plannedTSS && back.swap == nil)
    }

    @Test func aCustomWorkoutRidesInTheWorldOnAnyRoute() throws {
        let app = AppSession.mock()
        let template = try #require(vo2(app).template)
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        app.openZephyrRide(template: template)
        let matched = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics, route: route,
                                   startM: 0)
        app.startZephyrRide(route: route, workout: matched)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        #expect(ride.template?.id == template.id)
        let player = try #require(ride.player)
        #expect(player.intervals.count == template.steps.count && player.ergWatts != nil)
    }

    @Test func aCustomWorkoutExportsToAScratchZwiftFolderAndSendsThroughTheMock() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "zephyr-zwift-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = AppSession.mock()
        let training = app.training
        let connections = ConnectionsStore(providers: app.connections.providers, training: training, zwiftDirectory: { folder })
        let template = try #require(vo2(app).template)
        let url = try #require(connections.saveToZwiftFolder(template))
        #expect(url.path == folder.appending(path: "Custom-VO2-fives.zwo").path)
        let xml = try String(contentsOf: url, encoding: .utf8)
        #expect(xml.contains("<textevent timeoffset=\"0\" message=\"Seated, smooth\"/>"))
        // The plan's folder sync leaves it alone.
        try ZwoFolderSync(directory: folder).sync(sessions: [], ftp: training.ftp)
        #expect(FileManager.default.fileExists(atPath: url.path))
        await connections.send(template, to: .garmin)
        let garmin = try #require(connections.provider(.garmin) as? MockConnection)
        #expect(garmin.sent.last?.name == "VO2 fives")
        #expect(garmin.sent.last?.steps.count == template.steps.count)
    }
}
