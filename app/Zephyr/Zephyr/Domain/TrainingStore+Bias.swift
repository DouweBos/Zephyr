// Domain/TrainingStore+Bias.swift
// Zephyr
//
// The rider's nudges on their plan, applied by the backend from today forward like any settings change.

import Foundation
import ZephyrKit

extension TrainingStore {
    /// Applies the nudges (nil or neutral clears them), re-planning from today on; the days it rewrote and the notes
    /// where a safety rule limited them, or nil when the backend couldn't be asked.
    func applyBias(_ bias: TrainingBias?) async -> (days: [PlanDayChange], notes: [String])? {
        guard let applied = await ask(.shape(bias?.isNeutral == false ? bias : nil)) else { return nil }
        return (applied.days ?? [], applied.heldBack ?? [])
    }

    /// The nudges this week plans with, for Today's one line; nil with none.
    var activeBias: TrainingBias? {
        let bias = (profile.trainingBias ?? .none).active(on: Calendar.training.startOfWeek(for: now()))
        return bias.isNeutral ? nil : bias
    }

    /// Where a safety rule limited the nudges in this week or the ones ahead, each said once.
    var nudgeNotes: [String] {
        let start = Calendar.training.startOfWeek(for: now())
        var seen = Set<String>()
        return plan.weeks.filter { $0.start >= start }.flatMap { $0.nudgeNotes ?? [] }.filter { seen.insert($0).inserted }
    }
}
