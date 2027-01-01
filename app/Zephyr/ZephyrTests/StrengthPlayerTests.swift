import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct StrengthPlayerTests {
    private func template() throws -> StrengthSessionTemplate {
        try #require(StrengthLibrary.session(id: "str-foundation-a"))
    }

    @Test func doneSetLogsItAndMovesOnAfterTheRest() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let model = StrengthSessionModel(template: try template(), equipment: .gym, history: [], now: start)
        #expect(model.currentExercise?.exerciseID == "squat")
        #expect(model.currentSetIndex == 0)
        model.completeCurrentSet(now: start)
        #expect(model.exercises[0].sets[0].completed)
        #expect(model.currentSetIndex == 1)
        #expect(model.rest?.seconds == 180)
        model.endRest()
        for _ in 1..<4 { model.completeCurrentSet(now: start) }
        // The last squat set done, the bench press comes up after its rest.
        #expect(model.currentExercise?.exerciseID == "bench-press")
        #expect(model.completedSets == 4)
    }

    @Test func skippingAnExerciseMovesOnAndCountsNoneOfItsSets() throws {
        let model = StrengthSessionModel(template: try template(), equipment: .gym, history: [])
        let total = model.totalSets
        model.completeCurrentSet()
        model.skip(0)
        #expect(model.currentExercise?.exerciseID == "bench-press")
        #expect(model.totalSets == total - 4)
        #expect(model.completedSets == 0)
        #expect(model.log().completedSets == 0)
    }

    @Test func swappingKeepsThePrescriptionUnderTheNewExercise() throws {
        let model = StrengthSessionModel(template: try template(), equipment: .gym, history: [])
        #expect(model.alternatives(at: 0).map(\.id).contains("front-squat"))
        model.substitute(0, with: "front-squat")
        let swapped = model.exercises[0]
        #expect(swapped.exerciseID == "front-squat")
        #expect(swapped.replaces == "squat")
        #expect(swapped.sets.count == 4 && swapped.sets.allSatisfy { $0.reps == 5 })
        #expect(model.prescription(for: swapped)?.restSec == 180)
        // The original comes back as an alternative, and taking it clears the swap.
        #expect(model.alternatives(at: 0).first?.id == "squat")
        model.substitute(0, with: "squat")
        #expect(model.exercises[0].replaces == nil)
    }

    @Test func tappingAnExerciseMakesItCurrent() throws {
        let model = StrengthSessionModel(template: try template(), equipment: .gym, history: [])
        model.skip(2)
        model.select(2)
        #expect(model.currentExercise?.exerciseID == "row")
        #expect(model.exercises[2].skipped == nil)
    }

    @Test func setsStartAtTheBackendsTargetWithLastTime() throws {
        let last = StrengthAnswer.LastSets(performedAt: .now.addingTimeInterval(-3 * 86_400), templateID: "str-foundation-a",
                                           isTimed: false, sets: Array(repeating: .init(reps: 6, weightKg: 60), count: 4))
        let answer = StrengthAnswer(equipment: .gym, last: ["squat": last],
                                    next: ["str-foundation-a": ["squat": .init(reps: 6, weightKg: 62.5, reason: .addWeight)]])
        let model = StrengthSessionModel(template: try template(), equipment: .gym, history: [], strength: answer)
        let squat = model.exercises[0]
        #expect(squat.sets.allSatisfy { $0.reps == 6 && $0.weightKg == 62.5 })
        #expect(model.target(for: squat)?.reason == .addWeight)
        #expect(model.last(for: "squat")?.sets.first?.weightKg == 60)
        // Another equipment's answer doesn't apply.
        let home = StrengthSessionModel(template: try template(), equipment: .home, history: [], strength: answer)
        #expect(home.target(for: home.exercises[0]) == nil)
    }

    @Test func theLogCarriesSkipsSwapsTimedSetsAndEquipment() throws {
        let model = StrengthSessionModel(template: try template(), equipment: .home, history: [])
        model.substitute(0, with: "front-squat")
        model.skip(4)
        for set in model.exercises[3].sets { model.toggleSet(exercise: "farmers-carry", set: set.id) }
        let log = model.log()
        #expect(log.equipment == .home)
        #expect(log.exercises[0].replaces == "squat")
        #expect(log.exercises[4].skipped == true)
        #expect(log.exercises[3].isTimed == true)
        // Timed sets count as done but weigh nothing in the volume.
        #expect(log.completedSets == 3)
        #expect(log.totalVolumeKg == 0)
    }

    @Test func aSessionLoggedOfflineQueuesAndGoesUpLater() async throws {
        let network = FITTransport()
        let app = AppSession.mock(signedIn: true) { network.forwarding($0) }
        app.startStrength(template: try template())
        let model = StrengthSessionModel(template: try template(), equipment: .gym, history: [])
        model.completeCurrentSet()
        network.isOffline = true
        let activity = await app.training.logStrength(model.log(), sessionID: nil)
        #expect(app.training.activity(id: activity.id) != nil)
        #expect(app.training.pending.count == 1)

        network.isOffline = false
        await app.training.refresh()
        #expect(app.training.pending.isEmpty)
        #expect(app.training.activity(id: activity.id)?.strength?.completedSets == 1)
    }
}
