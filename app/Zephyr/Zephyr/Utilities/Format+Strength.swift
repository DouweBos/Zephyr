// Utilities/Format+Strength.swift
// Zephyr
//
// How strength numbers read: weights, sets, targets and the reason behind the next one.

import Foundation
import ZephyrKit

extension Format {
    static func kg(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1)))) kg"
    }

    static func rpe(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }

    /// One set as done: "8 × 22.5 kg", "8 reps", or "45 s" for a hold.
    static func strengthSet(reps: Int, weightKg: Double, isTimed: Bool) -> String {
        if isTimed { return weightKg > 0 ? "\(reps) s × \(kg(weightKg))" : "\(reps) s" }
        return weightKg > 0 ? "\(reps) × \(kg(weightKg))" : "\(reps) reps"
    }

    static func strengthTarget(_ target: StrengthAnswer.Target, isTimed: Bool) -> String {
        strengthSet(reps: target.reps, weightKg: target.weightKg ?? 0, isTimed: isTimed)
    }

    /// Last time's sets in one line: "8 · 8 · 7 × 20 kg" when the weight held, else each set in full.
    static func lastSets(_ last: StrengthAnswer.LastSets) -> String {
        let weights = Set(last.sets.map(\.weightKg))
        if weights.count == 1, let weight = weights.first {
            let reps = last.sets.map { "\($0.reps)" }.joined(separator: " · ")
            if last.isTimed { return weight > 0 ? "\(reps) s × \(kg(weight))" : "\(reps) s" }
            return weight > 0 ? "\(reps) × \(kg(weight))" : "\(reps) reps"
        }
        return last.sets.map { strengthSet(reps: $0.reps, weightKg: $0.weightKg, isTimed: last.isTimed) }.joined(separator: ", ")
    }

    static func targetReason(_ reason: StrengthAnswer.Reason) -> String {
        switch reason {
        case .start: "Start here"
        case .addWeight: "Add weight"
        case .addRep: "One more rep"
        case .repeat: "Repeat last time"
        case .harderVariant: "Try a harder variant"
        }
    }
}
