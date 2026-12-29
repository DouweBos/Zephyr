// Components/WorkoutBlockEditor.swift
// Zephyr
//
// One block of the workout builder: its length, targets in % of FTP with the watts beside them, cadence, repeats
// and a cue, with buttons to move or remove it.

import SwiftUI
import ZephyrKit

struct WorkoutBlockEditor: View {
    let block: WorkoutBlock
    let model: WorkoutBuilderModel
    let ftp: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            header
            switch block.kind {
            case .warmup, .cooldown, .ramp:
                durationRow("Duration", \.durationSec)
                powerRow("From", \.power)
                powerRow("To", \.powerEnd)
            case .steady:
                durationRow("Duration", \.durationSec)
                allOutToggle
                powerRow(block.allOut ? "Expected effort" : "Power", \.power)
                cadenceRow("Cadence", \.cadence)
            case .freeRide:
                durationRow("Duration", \.durationSec)
                powerRow("Expected effort", \.power)
                cadenceRow("Cadence", \.cadence)
            case .intervals:
                StepperRow(label: "Repeats", value: "\(block.repeats) ×",
                           increment: { model.update(block.id) { $0.repeats += 1 } },
                           decrement: { model.update(block.id) { $0.repeats -= 1 } })
                Text("ON").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                durationRow("Duration", \.durationSec)
                allOutToggle
                powerRow(block.allOut ? "Expected effort" : "Power", \.power)
                cadenceRow("Cadence", \.cadence)
                Text("OFF").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                durationRow("Duration", \.offDurationSec, allowsZero: true)
                powerRow("Power", \.offPower)
                cadenceRow("Cadence", \.offCadence)
            case .set:
                StepperRow(label: "Repeats", value: "\(block.repeats) ×",
                           increment: { model.update(block.id) { $0.repeats += 1 } },
                           decrement: { model.update(block.id) { $0.repeats -= 1 } })
                WorkoutSetStepsEditor(block: block, model: model, ftp: ftp)
            }
            if block.kind != .set { cueField }
        }
        .card(padding: Theme.Spacing.md)
    }

    private var cueField: some View {
        TextField("Cue (optional)", text: Binding(get: { block.cue }, set: { text in model.update(block.id) { $0.cue = text } }))
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Cue shown at the start of the \(block.kind.title.lowercased())")
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: block.kind.symbol)
                .foregroundStyle(Theme.zone(block.kind == .freeRide ? 0.5 : block.peakPower))
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(block.kind.title).font(.cardTitle).foregroundStyle(Theme.textPrimary)
            Text(Format.clock(block.totalSec)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            Spacer()
            iconButton("chevron.up", "Move \(block.kind.title.lowercased()) up", enabled: model.canMove(block.id, by: -1)) {
                model.move(block.id, by: -1)
            }
            iconButton("chevron.down", "Move \(block.kind.title.lowercased()) down", enabled: model.canMove(block.id, by: 1)) {
                model.move(block.id, by: 1)
            }
            iconButton("trash", "Remove \(block.kind.title.lowercased())", enabled: true) { model.remove(block.id) }
        }
    }

    private func iconButton(_ symbol: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var allOutToggle: some View {
        Toggle("All out, trainer released", isOn: Binding(get: { block.allOut }, set: { on in model.update(block.id) { $0.allOut = on } }))
            .font(.subheadline)
    }

    private func durationRow(_ label: String, _ path: WritableKeyPath<WorkoutBlock, Int>, allowsZero: Bool = false) -> some View {
        StepperRow(label: label, value: Format.clock(block[keyPath: path]),
                   increment: { model.update(block.id) { $0[keyPath: path] = WorkoutBuilderModel.durationStep($0[keyPath: path], up: true) } },
                   decrement: {
                       model.update(block.id) { block in
                           let seconds = block[keyPath: path]
                           block[keyPath: path] = allowsZero && seconds <= 5 ? 0 : WorkoutBuilderModel.durationStep(seconds, up: false)
                       }
                   })
    }

    private func powerRow(_ label: String, _ path: WritableKeyPath<WorkoutBlock, Double>) -> some View {
        let fraction = block[keyPath: path]
        return StepperRow(label: label, value: "\(Int((fraction * 100).rounded()))% · \(Int((fraction * ftp).rounded())) W",
                          tint: Theme.zone(fraction),
                          increment: { model.update(block.id) { $0[keyPath: path] = (($0[keyPath: path] * 100).rounded() + 1) / 100 } },
                          decrement: { model.update(block.id) { $0[keyPath: path] = (($0[keyPath: path] * 100).rounded() - 1) / 100 } })
    }

    @ViewBuilder
    private func cadenceRow(_ label: String, _ path: WritableKeyPath<WorkoutBlock, Int?>) -> some View {
        Toggle(label, isOn: Binding(get: { block[keyPath: path] != nil },
                                    set: { on in model.update(block.id) { $0[keyPath: path] = on ? 90 : nil } }))
            .font(.subheadline)
        if let rpm = block[keyPath: path] {
            StepperRow(label: "Target", value: "\(rpm) rpm",
                       increment: { model.update(block.id) { $0[keyPath: path] = rpm + 5 } },
                       decrement: { model.update(block.id) { $0[keyPath: path] = rpm - 5 } })
        }
    }
}

/// A labelled value with − and + buttons: steppers with the value where the rider reads it.
struct StepperRow: View {
    let label: String
    let value: String
    var tint: Color = Theme.textPrimary
    let increment: () -> Void
    let decrement: () -> Void

    var body: some View {
        // At large text the label moves above, so the value and its buttons keep one line.
        ViewThatFits(in: .horizontal) {
            HStack {
                title
                Spacer()
                control
            }
            VStack(alignment: .leading, spacing: 2) {
                title
                HStack {
                    Spacer()
                    control
                }
            }
        }
    }

    private var title: some View {
        Text(label).font(.subheadline).foregroundStyle(Theme.textSecondary)
    }

    private var control: some View {
        HStack {
            Text(value).font(.metricSmall).foregroundStyle(tint)
            Stepper(label, onIncrement: increment, onDecrement: decrement)
                .labelsHidden()
                .accessibilityLabel(label)
                .accessibilityValue(value)
        }
    }
}

#Preview("Workout block editor") {
    let model = WorkoutBuilderModel()
    ScrollView {
        VStack(spacing: Theme.Spacing.md) {
            ForEach(model.blocks) { WorkoutBlockEditor(block: $0, model: model, ftp: 260) }
        }
        .padding()
    }
    .background(Theme.background)
}
