// Views/StrengthSessionView.swift
// Zephyr
//
// Logging a strength session: each exercise's variant for your equipment, sets you tick off, reps and weight, and the
// rest before the next set.

import SwiftUI
import ZephyrKit

struct StrengthSessionView: View {
    @Environment(AppSession.self) private var app
    @State private var model: StrengthSessionModel

    init(target: AppSession.StrengthSessionTarget, training: TrainingStore) {
        _model = State(initialValue: StrengthSessionModel(
            template: target.template, equipment: training.profile.equipment,
            history: training.activities))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    summary
                    ForEach(model.exercises) { log in
                        ExerciseCard(model: model, log: log)
                    }
                    effort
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
            .safeAreaInset(edge: .bottom) {
                if let rest = model.rest {
                    RestTimerBar(rest: rest, onExtend: { model.extendRest() }, onSkip: { model.endRest() })
                        .padding(Theme.Spacing.md)
                        .frame(maxWidth: 640)
                }
            }
            .task(id: model.rest?.endsAt) {
                guard let end = model.rest?.endsAt else { return }
                try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
                guard !Task.isCancelled, model.rest?.endsAt == end else { return }
                Haptics.play(.success)
                model.endRest()
            }
            .navigationTitle(model.template.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { app.closeStrength() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finish") { Task { await app.logStrength(model.log()) } }
                        .disabled(model.completedSets == 0)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 640)
        #endif
    }

    // Session RPE: one rating for the whole session is the validated load measure for lifting.
    private var effort: some View {
        LabeledContent {
            Picker("Session effort", selection: Binding(get: { model.sessionRPE }, set: { model.rateSession($0) })) {
                Text("Not rated").tag(Int?.none)
                ForEach(1...10, id: \.self) { rpe in
                    Text("\(rpe) · \(Self.effortName(rpe))").tag(Int?.some(rpe))
                }
            }
            .labelsHidden()
            .accessibilityLabel("Session effort")
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("How hard was it?").font(.cardTitle)
                Text("Rate the whole session when you finish. It sets the load.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
    }

    static func effortName(_ rpe: Int) -> String {
        switch rpe {
        case ...2: "Very easy"
        case 3...4: "Easy"
        case 5...6: "Moderate"
        case 7...8: "Hard"
        case 9: "Very hard"
        default: "Maximal"
        }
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
