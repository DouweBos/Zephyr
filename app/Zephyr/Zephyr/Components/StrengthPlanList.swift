// Components/StrengthPlanList.swift
// Zephyr
//
// A strength session's exercises in the variant for some equipment: name, cue, sets × reps, RPE, rest and the next target.

import SwiftUI
import ZephyrKit

struct StrengthPlanList: View {
    let template: StrengthSessionTemplate
    let equipment: Equipment
    /// The backend's next target per exercise id, for a signed-in rider with a last time.
    var targets: [String: StrengthAnswer.Target] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("EXERCISES · \(equipment.title.uppercased())")
                .font(.sectionLabel)
                .foregroundStyle(Theme.textSecondary)
                .padding([.horizontal, .top], Theme.Spacing.md)
            ForEach(template.exercises) { prescription in
                if let exercise = StrengthLibrary.exercise(id: prescription.exerciseID) {
                    row(exercise, prescription)
                    if prescription.id != template.exercises.last?.id { Divider().padding(.leading, 56) }
                }
            }
        }
        .panel()
    }

    private func row(_ exercise: Exercise, _ prescription: StrengthPrescription) -> some View {
        let variant = exercise.variant(for: equipment)
        return HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: exercise.pattern.symbol)
                .frame(width: 28)
                .foregroundStyle(Theme.info)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(variant.name).font(.rowTitle)
                Text(variant.cue).font(.caption).foregroundStyle(Theme.textSecondary)
                if let target = targets[exercise.id], target.reason != .start {
                    Text("Next \(Format.strengthTarget(target, isTimed: prescription.isTimed))")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.accent)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(prescription.sets)×\(prescription.reps)\(prescription.isTimed ? "s" : "")")
                    .font(.metricSmall)
                Text("RPE \(Format.rpe(prescription.rpe)) · \(prescription.restSec) s rest")
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(Theme.Spacing.md)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Strength plan list") {
    let template = StrengthLibrary.sessions[0]
    ScrollView {
        StrengthPlanList(template: template, equipment: .home,
                         targets: [template.exercises[0].exerciseID: .init(reps: 6, weightKg: 18, reason: .addWeight)])
            .padding()
    }
    .background(Theme.background)
    .environment(AppSession.preview())
}
