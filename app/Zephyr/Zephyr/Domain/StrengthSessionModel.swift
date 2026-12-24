// Domain/StrengthSessionModel.swift
// Zephyr
//
// One strength session being logged: sets × reps × weight per exercise, seeded from last time.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class StrengthSessionModel {
    let template: StrengthSessionTemplate
    let equipment: Equipment
    private(set) var exercises: [ExerciseLog]
    private(set) var startedAt: Date
    var notes = ""
    /// One rating for the whole session, the way session RPE is measured.
    private(set) var sessionRPE: Int?

    init(template: StrengthSessionTemplate, equipment: Equipment, history: [Activity], now: Date = .now) {
        self.template = template
        self.equipment = equipment
        startedAt = now
        let previous = history.compactMap(\.strength).sorted { $0.performedAt > $1.performedAt }
        exercises = template.exercises.map { prescription in
            let loaded = StrengthLibrary.exercise(id: prescription.exerciseID)?.variant(for: equipment).isLoaded ?? false
            let lastWeight = previous.lazy
                .compactMap { $0.exercises.first { $0.exerciseID == prescription.exerciseID }?.sets.last?.weightKg }
                .first
            let weight = loaded ? (lastWeight ?? (equipment == .gym ? 20 : 8)) : 0
            let sets = (0..<prescription.sets).map { _ in
                SetLog(reps: prescription.reps, weightKg: weight, rpe: nil, completed: false)
            }
            return ExerciseLog(exerciseID: prescription.exerciseID, sets: sets)
        }
    }

    func prescription(for log: ExerciseLog) -> StrengthPrescription? {
        template.exercises.first { $0.exerciseID == log.exerciseID }
    }

    func rateSession(_ rpe: Int?) {
        sessionRPE = rpe.map { min(max($0, 1), 10) }
    }

    func toggleSet(exercise: String, set: UUID) {
        update(exercise, set) { $0.completed.toggle() }
    }

    func setReps(_ reps: Int, exercise: String, set: UUID) {
        update(exercise, set) { $0.reps = max(0, reps) }
    }

    /// Changing one set's weight carries forward to the sets after it that aren't done yet.
    func setWeight(_ weight: Double, exercise: String, set: UUID) {
        guard let exerciseIndex = exercises.firstIndex(where: { $0.exerciseID == exercise }),
              let setIndex = exercises[exerciseIndex].sets.firstIndex(where: { $0.id == set }) else { return }
        for index in setIndex..<exercises[exerciseIndex].sets.count
        where index == setIndex || !exercises[exerciseIndex].sets[index].completed {
            exercises[exerciseIndex].sets[index].weightKg = max(0, weight)
        }
    }

    var completedSets: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.completed).count } }
    var totalSets: Int { exercises.reduce(0) { $0 + $1.sets.count } }

    func log(now: Date = .now) -> StrengthLog {
        let minutes = max(1, Int(now.timeIntervalSince(startedAt) / 60))
        return StrengthLog(templateID: template.id, performedAt: startedAt,
                           durationMinutes: min(minutes, template.durationMinutes * 2), exercises: exercises, notes: notes,
                           sessionRPE: sessionRPE.map(Double.init))
    }

    func estimatedTSS(now: Date = .now) -> Double {
        let log = log(now: now)
        let elapsed = completedSets == 0 ? log : StrengthLog(
            templateID: log.templateID, performedAt: log.performedAt,
            durationMinutes: max(log.durationMinutes, template.durationMinutes * completedSets / max(totalSets, 1)),
            exercises: log.exercises, sessionRPE: log.sessionRPE)
        return StrengthLoad.estimate(log: elapsed, template: template)
    }

    private func update(_ exercise: String, _ set: UUID, _ change: (inout SetLog) -> Void) {
        guard let exerciseIndex = exercises.firstIndex(where: { $0.exerciseID == exercise }),
              let setIndex = exercises[exerciseIndex].sets.firstIndex(where: { $0.id == set }) else { return }
        change(&exercises[exerciseIndex].sets[setIndex])
    }
}
