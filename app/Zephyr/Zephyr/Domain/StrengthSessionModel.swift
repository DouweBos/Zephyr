// Domain/StrengthSessionModel.swift
// Zephyr
//
// One strength session being done: an exercise at a time, sets seeded from the backend's next target or last time, the
// rest between sets, and exercises skipped or swapped for another of the same movement pattern.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class StrengthSessionModel {
    let template: StrengthSessionTemplate
    let equipment: Equipment
    private(set) var exercises: [ExerciseLog] = []
    private(set) var startedAt: Date
    /// The exercise the player shows, by index into `exercises`.
    private(set) var currentIndex = 0
    var notes = ""
    /// One rating for the whole session, the way session RPE is measured.
    private(set) var sessionRPE: Int?
    /// The rest running before the next set, from the set just done.
    private(set) var rest: StrengthRest?
    @ObservationIgnored private let progress: StrengthAnswer?
    @ObservationIgnored private let history: [StrengthLog]

    init(template: StrengthSessionTemplate, equipment: Equipment, history: [Activity], strength: StrengthAnswer? = nil,
         now: Date = .now) {
        self.template = template
        self.equipment = equipment
        startedAt = now
        progress = strength?.equipment == equipment ? strength : nil
        self.history = history.compactMap(\.strength)
        exercises = template.exercises.map { prescription in
            ExerciseLog(exerciseID: prescription.exerciseID,
                        sets: seededSets(prescription, exerciseID: prescription.exerciseID, useTarget: true),
                        isTimed: prescription.isTimed ? true : nil)
        }
    }

    // MARK: - What the player shows

    var currentExercise: ExerciseLog? { exercises.indices.contains(currentIndex) ? exercises[currentIndex] : nil }
    /// The first set of the current exercise still to do.
    var currentSetIndex: Int? { currentExercise?.sets.firstIndex { !$0.completed } }
    var completedSets: Int { exercises.filter { $0.skipped != true }.reduce(0) { $0 + $1.sets.filter(\.completed).count } }
    var totalSets: Int { exercises.filter { $0.skipped != true }.reduce(0) { $0 + $1.sets.count } }
    /// Every set of every exercise not skipped is done.
    var isComplete: Bool { completedSets > 0 && completedSets == totalSets }

    func prescription(for log: ExerciseLog) -> StrengthPrescription? {
        template.exercises.first { $0.exerciseID == (log.replaces ?? log.exerciseID) }
    }

    /// The backend's next target, for an exercise as the session prescribes it (not one swapped in).
    func target(for log: ExerciseLog) -> StrengthAnswer.Target? {
        log.replaces == nil ? progress?.target(session: template.id, exercise: log.exerciseID) : nil
    }

    func last(for exerciseID: String) -> StrengthAnswer.LastSets? {
        progress?.last[exerciseID] ?? StrengthAnswer.lastSets(in: history, exerciseID: exerciseID, equipment: equipment)
    }

    /// Exercises of the same movement pattern not already in the session, and the original when one was swapped in.
    func alternatives(at index: Int) -> [Exercise] {
        guard exercises.indices.contains(index) else { return [] }
        let log = exercises[index]
        let original = log.replaces ?? log.exerciseID
        let inSession = Set(exercises.map(\.exerciseID))
        let others = StrengthLibrary.alternatives(to: original).filter { !inSession.contains($0.id) }
        let back = log.replaces.flatMap { StrengthLibrary.exercise(id: $0) }.map { [$0] } ?? []
        return back + others
    }

    // MARK: - Doing it

    /// Logs the current set as it stands, starts the rest, and moves to the next exercise once this one's done.
    func completeCurrentSet(now: Date = .now) {
        guard let log = currentExercise, let setIndex = currentSetIndex else { return }
        toggleSet(exercise: log.exerciseID, set: log.sets[setIndex].id, now: now)
        if currentSetIndex == nil { advance() }
    }

    func select(_ index: Int) {
        guard exercises.indices.contains(index) else { return }
        exercises[index].skipped = nil
        currentIndex = index
    }

    /// None of its sets count; the next exercise still to do comes up.
    func skip(_ index: Int) {
        guard exercises.indices.contains(index) else { return }
        exercises[index].skipped = true
        if index == currentIndex { advance() }
    }

    /// Puts `exerciseID` in place of the exercise at `index` with the same prescription, seeded from its own last time.
    func substitute(_ index: Int, with exerciseID: String) {
        guard exercises.indices.contains(index), let prescription = prescription(for: exercises[index]) else { return }
        let original = exercises[index].replaces ?? exercises[index].exerciseID
        let isOriginal = exerciseID == original
        exercises[index] = ExerciseLog(
            exerciseID: exerciseID, sets: seededSets(prescription, exerciseID: exerciseID, useTarget: isOriginal),
            isTimed: prescription.isTimed ? true : nil, replaces: isOriginal ? nil : original)
    }

    func rateSession(_ rpe: Int?) {
        sessionRPE = rpe.map { min(max($0, 1), 10) }
    }

    /// Ticking a set off starts the exercise's rest before the next one; unticking leaves a running rest as it is.
    func toggleSet(exercise: String, set: UUID, now: Date = .now) {
        update(exercise, set) { $0.completed.toggle() }
        if let next = StrengthRest.after(completing: set, in: exercises, template: template, at: now) {
            rest = next
        } else if exercises.first(where: { $0.exerciseID == exercise })?.sets.first(where: { $0.id == set })?.completed == true {
            rest = nil
        }
    }

    func extendRest(by seconds: Int = 15) { rest?.extend(by: seconds) }
    func endRest() { rest = nil }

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

    // MARK: - The log

    func log(now: Date = .now) -> StrengthLog {
        let minutes = max(1, Int(now.timeIntervalSince(startedAt) / 60))
        return StrengthLog(templateID: template.id, performedAt: startedAt,
                           durationMinutes: min(minutes, template.durationMinutes * 2), exercises: exercises, notes: notes,
                           sessionRPE: sessionRPE.map(Double.init), equipment: equipment)
    }

    func estimatedTSS(now: Date = .now) -> Double {
        let log = log(now: now)
        let elapsed = completedSets == 0 ? log : StrengthLog(
            templateID: log.templateID, performedAt: log.performedAt,
            durationMinutes: max(log.durationMinutes, template.durationMinutes * completedSets / max(totalSets, 1)),
            exercises: log.exercises, sessionRPE: log.sessionRPE)
        return StrengthLoad.estimate(log: elapsed, template: template)
    }

    // MARK: - Helpers

    /// Reps from the target, else the prescription; weight from the target, else last time, else a first guess.
    private func seededSets(_ prescription: StrengthPrescription, exerciseID: String, useTarget: Bool) -> [SetLog] {
        let loaded = StrengthLibrary.exercise(id: exerciseID)?.variant(for: equipment).isLoaded ?? false
        let target = useTarget ? progress?.target(session: template.id, exercise: exerciseID) : nil
        let lastWeight = last(for: exerciseID)?.sets.last?.weightKg
        let weight = loaded ? (target?.weightKg ?? lastWeight ?? (equipment == .gym ? 20 : 8)) : 0
        let reps = target?.reps ?? prescription.reps
        return (0..<prescription.sets).map { _ in SetLog(reps: reps, weightKg: weight, rpe: nil, completed: false) }
    }

    /// The next exercise after the current one with sets to do, wrapping round; the current one stays when none has.
    private func advance() {
        let order = exercises.indices.map { (currentIndex + 1 + $0) % exercises.count }
        if let next = order.first(where: { exercises[$0].skipped != true && exercises[$0].sets.contains { !$0.completed } }) {
            currentIndex = next
        }
    }

    private func update(_ exercise: String, _ set: UUID, _ change: (inout SetLog) -> Void) {
        guard let exerciseIndex = exercises.firstIndex(where: { $0.exerciseID == exercise }),
              let setIndex = exercises[exerciseIndex].sets.firstIndex(where: { $0.id == set }) else { return }
        change(&exercises[exerciseIndex].sets[setIndex])
    }
}
