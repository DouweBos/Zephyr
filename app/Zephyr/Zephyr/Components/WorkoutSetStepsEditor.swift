// Components/WorkoutSetStepsEditor.swift
// Zephyr
//
// The steps of a multi-step set block (over-unders and the like): each step's length, target, cadence and cue, in
// riding order, with a step added or removed.

import SwiftUI
import ZephyrKit

struct WorkoutSetStepsEditor: View {
    let block: WorkoutBlock
    let model: WorkoutBuilderModel
    let ftp: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            ForEach(Array(block.steps.enumerated()), id: \.element.id) { index, step in
                stepRows(index, step)
                Divider()
            }
            Button { model.addStep(to: block.id) } label: { Label("Add a step", systemImage: "plus") }
                .buttonStyle(.borderless)
                .disabled(block.steps.count >= WorkoutBuilderModel.maxSetSteps)
                .accessibilityLabel("Add a step to the set")
        }
    }

    @ViewBuilder private func stepRows(_ index: Int, _ step: WorkoutBlock.Step) -> some View {
        HStack {
            Text("STEP \(index + 1)").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Spacer()
            Button { model.removeStep(step.id, from: block.id) } label: {
                Image(systemName: "minus.circle").frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(block.steps.count <= WorkoutBuilderModel.minSetSteps)
            .accessibilityLabel("Remove step \(index + 1)")
        }
        StepperRow(label: "Duration", value: Format.clock(step.durationSec),
                   increment: { change(index) { $0.durationSec = WorkoutBuilderModel.durationStep($0.durationSec, up: true) } },
                   decrement: { change(index) { $0.durationSec = WorkoutBuilderModel.durationStep($0.durationSec, up: false) } })
        Toggle("All out, trainer released", isOn: Binding(get: { step.allOut }, set: { on in change(index) { $0.allOut = on } }))
            .font(.subheadline)
        StepperRow(label: step.allOut ? "Expected effort" : "Power",
                   value: "\(Int((step.power * 100).rounded()))% · \(Int((step.power * ftp).rounded())) W", tint: Theme.zone(step.power),
                   increment: { change(index) { $0.power = (($0.power * 100).rounded() + 1) / 100 } },
                   decrement: { change(index) { $0.power = (($0.power * 100).rounded() - 1) / 100 } })
        Toggle("Cadence", isOn: Binding(get: { step.cadence != nil }, set: { on in change(index) { $0.cadence = on ? 90 : nil } }))
            .font(.subheadline)
        if let rpm = step.cadence {
            StepperRow(label: "Target", value: "\(rpm) rpm",
                       increment: { change(index) { $0.cadence = rpm + 5 } },
                       decrement: { change(index) { $0.cadence = rpm - 5 } })
        }
        TextField("Cue (optional)", text: Binding(get: { step.cue }, set: { text in change(index) { $0.cue = text } }))
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Cue shown at the start of step \(index + 1)")
    }

    private func change(_ index: Int, _ edit: @escaping (inout WorkoutBlock.Step) -> Void) {
        model.update(block.id) { block in
            guard block.steps.indices.contains(index) else { return }
            edit(&block.steps[index])
        }
    }
}

#Preview("Workout set block") {
    let model = WorkoutBuilderModel()
    model.add(.set)
    return ScrollView {
        VStack(spacing: Theme.Spacing.md) {
            ForEach(model.blocks.filter { $0.kind == .set }) { WorkoutBlockEditor(block: $0, model: model, ftp: 260) }
        }
        .padding()
    }
    .background(Theme.background)
}
