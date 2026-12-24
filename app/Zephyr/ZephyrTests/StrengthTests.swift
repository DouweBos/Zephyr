import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct StrengthTests {
    private func model(equipment: Equipment = .gym, history: [Activity] = []) -> StrengthSessionModel {
        let template = StrengthLibrary.sessions.first { $0.phase == .foundation }!
        return StrengthSessionModel(template: template, equipment: equipment, history: history)
    }

    @Test func setsFollowThePrescription() {
        let session = model()
        #expect(session.totalSets == session.template.exercises.reduce(0) { $0 + $1.sets })
        #expect(session.completedSets == 0)
    }

    @Test func weightCarriesForwardToSetsNotDone() throws {
        let session = model()
        let loaded = try #require(session.exercises.first { $0.sets.first?.weightKg ?? 0 > 0 })
        let sets = loaded.sets
        session.toggleSet(exercise: loaded.exerciseID, set: sets[0].id)
        session.setWeight(60, exercise: loaded.exerciseID, set: sets[0].id)
        let updated = try #require(session.exercises.first { $0.exerciseID == loaded.exerciseID })
        #expect(updated.sets.allSatisfy { $0.weightKg == 60 })
    }

    @Test func noEquipmentMeansBodyweight() {
        let session = model(equipment: .none)
        #expect(session.exercises.allSatisfy { $0.sets.allSatisfy { $0.weightKg == 0 } })
    }

    @Test func loggingAddsALoadedActivity() throws {
        let app = AppSession.mock()
        app.startStrength(nil)
        let target = try #require(app.strength)
        let session = StrengthSessionModel(template: target.template, equipment: .gym, history: [],
                                           now: .now.addingTimeInterval(-40 * 60))
        for exercise in session.exercises { for set in exercise.sets { session.toggleSet(exercise: exercise.exerciseID, set: set.id) } }
        let before = app.training.activities.count
        app.logStrength(session.log())
        #expect(app.training.activities.count == before + 1)
        #expect((app.training.activities.last { $0.sport == .strength }?.tss ?? 0) > 10)
        #expect(app.strength == nil)
    }

    @Test func sessionEffortSetsTheLoad() {
        let session = model(equipment: .gym)
        for exercise in session.exercises { for set in exercise.sets { session.toggleSet(exercise: exercise.exerciseID, set: set.id) } }
        session.rateSession(9)
        let hard = session.estimatedTSS()
        session.rateSession(4)
        #expect(session.log().sessionRPE == 4)
        #expect(session.estimatedTSS() < hard)
        session.rateSession(14)
        #expect(session.sessionRPE == 10)
    }
}
