// Views/StrengthSessionView.swift
// Zephyr
//
// Logging a strength session: each exercise's variant for your equipment, sets you tick off, reps and weight.

import SwiftUI
import ZephyrKit

struct StrengthSessionView: View {
    @Environment(AppSession.self) private var app
    @State private var model: StrengthSessionModel

    init(target: AppSession.StrengthSessionTarget, training: TrainingStore) {
        _model = State(initialValue: StrengthSessionModel(
            template: target.template, equipment: training.profile.equipment,
            history: training.activities, bodyWeightKg: training.profile.weightKg))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    summary
                    ForEach(model.exercises) { log in
                        ExerciseCard(model: model, log: log)
                    }
                    TextField("Notes", text: $model.notes, axis: .vertical)
                        .lineLimit(2...5)
                        .textFieldStyle(.plain)
                        .card()
                }
                .padding(Theme.Spacing.lg)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle(model.template.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { app.closeStrength() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finish") { app.logStrength(model.log()) }
                        .disabled(model.completedSets == 0)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 640)
        #endif
    }

    private var summary: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: Theme.Spacing.xl) {
                MetricTile(label: "Time", value: Format.clock(Int(context.date.timeIntervalSince(model.startedAt))))
                MetricTile(label: "Sets", value: "\(model.completedSets)/\(model.totalSets)")
                MetricTile(label: "Load", value: Format.tss(model.estimatedTSS(now: context.date)))
                MetricTile(label: "Phase", value: model.template.phase.title)
            }
        }
        .card()
    }
}

private struct ExerciseCard: View {
    let model: StrengthSessionModel
    let log: ExerciseLog

    var body: some View {
        if let exercise = StrengthLibrary.exercise(id: log.exerciseID) {
            let variant = exercise.variant(for: model.equipment)
            let prescription = model.prescription(for: log)
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(alignment: .top) {
                    Image(systemName: exercise.pattern.symbol)
                        .font(.title3)
                        .foregroundStyle(Theme.info)
                        .frame(width: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(variant.name).font(.cardTitle)
                        Text(variant.cue).font(.caption).foregroundStyle(Theme.textSecondary)
                        if let prescription {
                            Text("RPE \(Int(prescription.rpe)) · rest \(Format.clock(prescription.restSec))")
                                .font(.monoCaption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                ForEach(Array(log.sets.enumerated()), id: \.element.id) { index, set in
                    SetRow(model: model, exerciseID: log.exerciseID, index: index, set: set,
                           isLoaded: variant.isLoaded, isTimed: prescription?.isTimed ?? false)
                }
            }
            .card()
        }
    }
}

private struct SetRow: View {
    let model: StrengthSessionModel
    let exerciseID: String
    let index: Int
    let set: SetLog
    let isLoaded: Bool
    let isTimed: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Text("\(index + 1)")
                .font(.monoCaption)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 18)
            Stepper(value: Binding(get: { set.reps }, set: { model.setReps($0, exercise: exerciseID, set: set.id) }),
                    in: 0...100) {
                Text("\(set.reps) \(isTimed ? "s" : "reps")").font(.metricSmall)
            }
            .accessibilityLabel("Set \(index + 1) \(isTimed ? "seconds" : "reps")")
            if isLoaded {
                Stepper(value: Binding(get: { set.weightKg },
                                       set: { model.setWeight($0, exercise: exerciseID, set: set.id) }),
                        in: 0...400, step: 2.5) {
                    Text("\(set.weightKg.formatted(.number.precision(.fractionLength(0...1)))) kg").font(.metricSmall)
                }
                .accessibilityLabel("Set \(index + 1) weight")
            }
            Spacer(minLength: 0)
            Button {
                model.toggleSet(exercise: exerciseID, set: set.id)
                Haptics.play(set.completed ? .tap : .success)
            } label: {
                Image(systemName: set.completed ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.completed ? Theme.success : Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.completed ? "Set \(index + 1) done" : "Mark set \(index + 1) done")
        }
    }
}

#Preview("Strength session") {
    let app = AppSession.preview()
    let template = StrengthLibrary.sessions[0]
    return StrengthSessionView(target: .init(session: nil, template: template), training: app.training)
        .environment(app)
}
