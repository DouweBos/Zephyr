// Domain/ShapeTrainingModel.swift
// Zephyr
//
// "Shape your training": the nudges being edited, how long they last, and what applying them changed.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class ShapeTrainingModel {
    enum Duration: String, CaseIterable, Identifiable {
        case block, untilChanged
        var id: String { rawValue }
        var title: String { self == .block ? "This block" : "Until I change it" }
    }

    private(set) var draft = TrainingBias()
    private(set) var duration: Duration = .block
    /// The days the last apply rewrote; nil until something was applied.
    private(set) var changes: [PlanDayChange]?
    /// Where the planner's rules limited the applied nudges.
    private(set) var notes: [String] = []
    /// Edited since loading or applying.
    private(set) var isDirty = false

    /// Starts editing from the rider's current nudges.
    func load(_ profile: AthleteProfile) {
        // Just applied and unchanged since: keep showing what changed.
        if changes != nil, !isDirty, draft == (profile.trainingBias ?? TrainingBias()) { return }
        draft = profile.trainingBias ?? TrainingBias()
        duration = !draft.isNeutral && draft.nudges.values.allSatisfy({ $0.until == nil }) ? .untilChanged : .block
        changes = nil
        notes = []
        isDirty = false
    }

    func stepAmount(_ focus: NudgeFocus, by delta: Int) {
        draft.setAmount(draft.amount(focus) + delta, for: focus)
        changes = nil
        isDirty = true
    }

    func stepIntensity(_ focus: NudgeFocus, by delta: Int) {
        draft.setIntensity(draft.intensity(focus) + delta, for: focus)
        changes = nil
        isDirty = true
    }

    func setDuration(_ duration: Duration) {
        self.duration = duration
        changes = nil
        isDirty = true
    }

    func resetDraft() {
        draft = TrainingBias()
        changes = nil
        isDirty = true
    }

    /// Applies the draft from today forward: the backend ends "this block" with the current block.
    @discardableResult
    func apply(to training: TrainingStore) async -> Bool {
        guard let shaped = await training.applyBias(draft, forThisBlock: duration == .block) else { return false }
        draft = training.profile.trainingBias ?? draft
        changes = shaped.days
        notes = shaped.notes
        isDirty = false
        return true
    }

    @discardableResult
    func clear(_ training: TrainingStore) async -> Bool {
        draft = TrainingBias()
        guard let shaped = await training.applyBias(nil) else { return false }
        changes = shaped.days
        notes = []
        isDirty = false
        return true
    }

    /// The focuses the rider can nudge: opted out of strength, there's no strength to nudge.
    static func focuses(for profile: AthleteProfile) -> [NudgeFocus] {
        NudgeFocus.allCases.filter { $0 != .strength || profile.plansStrength }
    }

    /// "More threshold and sweet spot, easier VO2max", or nil when nothing is nudged.
    static func summary(of bias: TrainingBias?) -> String? {
        guard let bias, !bias.isNeutral else { return nil }
        let parts = NudgeFocus.allCases.flatMap { focus -> [String] in
            var parts: [String] = []
            let amount = focus.amountLabel(bias.amount(focus))
            if bias.amount(focus) != 0 { parts.append("\(amount == "None" ? "no" : amount.lowercased()) \(focus.phrase)") }
            if bias.intensity(focus) != 0 {
                parts.append("\(NudgeFocus.intensityLabel(bias.intensity(focus)).lowercased()) \(focus.phrase)")
            }
            return parts
        }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
