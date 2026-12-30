// Domain/TrainingStore+Bias.swift
// Zephyr
//
// The rider's nudges on their plan, applied by the backend from today forward like any settings change.

import Foundation
import ZephyrKit

extension TrainingStore {
    /// Applies the nudges (nil or neutral clears them), re-planning from today on; the days it rewrote and the notes
    /// where a safety rule limited them, or nil when the backend couldn't be asked. `forThisBlock` true has the backend end
    /// them with the block, false keeps them until changed, nil keeps the ends they carry (Undo).
    func applyBias(_ bias: TrainingBias?, forThisBlock: Bool? = nil) async -> (days: [PlanDayChange], notes: [String])? {
        let bias = bias?.isNeutral == false ? bias : nil
        guard let applied = await ask(.shape(bias, forThisBlock: bias == nil ? nil : forThisBlock)) else { return nil }
        return (applied.days ?? [], applied.heldBack ?? [])
    }

    /// The nudges this week plans with, as Today's answer says, for its one line; nil with none.
    var activeBias: TrainingBias? { todayAnswer?.activeBias }

    /// Where a safety rule limited the nudges in this week or the ones ahead, each said once.
    var nudgeNotes: [String] { todayAnswer?.nudgeNotes ?? [] }
}
