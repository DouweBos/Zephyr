// Domain/TrainingStore+Strength.swift
// Zephyr
//
// Strength history for the player and Library: the backend's last sets and next targets, or the history's own last
// sets before the backend has answered.

import Foundation
import ZephyrKit

extension TrainingStore {
    /// The backend's next targets for the session's exercises, while they're for the equipment the rider trains with.
    func strengthTargets(for template: StrengthSessionTemplate) -> [String: StrengthAnswer.Target] {
        guard let answer = strengthProgress, answer.equipment == profile.equipment else { return [:] }
        return answer.next[template.id] ?? [:]
    }

    /// An exercise's sets the last time, as the backend answered; else the latest log here with that exercise done.
    func lastSets(for exerciseID: String) -> StrengthAnswer.LastSets? {
        if let answer = strengthProgress, answer.equipment == profile.equipment, let last = answer.last[exerciseID] {
            return last
        }
        return StrengthAnswer.lastSets(in: activities.compactMap(\.strength), exerciseID: exerciseID, equipment: profile.equipment)
    }
}
