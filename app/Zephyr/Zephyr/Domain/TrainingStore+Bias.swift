// Domain/TrainingStore+Bias.swift
// Zephyr
//
// The rider's nudges on their plan, applied from today forward like any settings change.

import Foundation
import ZephyrKit

extension TrainingStore {
    /// Applies the nudges (nil or neutral clears them), re-planning from today on, and returns the days it rewrote.
    func applyBias(_ bias: TrainingBias?) -> [PlanDayChange] {
        let before = plan
        updateProfile { $0.trainingBias = bias?.isNeutral == false ? bias : nil }
        return PlanDayChange.changes(from: before, to: plan, from: now())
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
