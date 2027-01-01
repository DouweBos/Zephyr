// Views/StrengthPlayerViews.swift
// Zephyr
//
// The strength player's parts: the header, the current set with last time and the next target, the session's
// exercises, and the effort asked when it's finished.

import SwiftUI
import ZephyrKit

struct StrengthPlayerHeader: View {
    let model: StrengthSessionModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text("Exercise \(model.currentIndex + 1) of \(model.exercises.count)".uppercased())
                    .font(.sectionLabel)
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: Theme.Spacing.xl) {
                    MetricTile(label: "Time", value: Format.clock(Int(context.date.timeIntervalSince(model.startedAt))))
                    MetricTile(label: "Sets", value: "\(model.completedSets)/\(model.totalSets)")
                    MetricTile(label: "Load", value: Format.tss(model.estimatedTSS(now: context.date)))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct CurrentExerciseCard: View {
    let model: StrengthSessionModel
    let onDone: () -> Void

    var body: some View {
        if let log = model.currentExercise, let setIndex = model.currentSetIndex,
           let exercise = StrengthLibrary.exercise(id: log.exerciseID) {
            let variant = exercise.variant(for: model.equipment)
            let prescription = model.prescription(for: log)
            let timed = prescription?.isTimed ?? false
            let set = log.sets[setIndex]
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(alignment: .top) {
                    Image(systemName: exercise.pattern.symbol)
                        .font(.title2)
                        .foregroundStyle(Theme.info)
                        .frame(width: 36)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(variant.name).font(.cardTitle)
                        Text(variant.cue).font(.callout).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                    exerciseMenu(log)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("Set \(setIndex + 1) of \(log.sets.count)").font(.metric)
                    Spacer()
                    if let prescription {
                        Text("RPE \(Format.rpe(prescription.rpe)) · rest \(Format.clock(prescription.restSec))")
                            .font(.monoCaption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Stepper(value: Binding(get: { set.reps }, set: { model.setReps($0, exercise: log.exerciseID, set: set.id) }),
                        in: 0...300, step: timed ? 5 : 1) {
                    Text(timed ? "\(set.reps) s" : "\(set.reps) reps").font(.metricSmall)
                }
                .accessibilityLabel(timed ? "Seconds" : "Reps")
                .accessibilityValue("\(set.reps)")
                if variant.isLoaded {
                    Stepper(value: Binding(get: { set.weightKg },
                                           set: { model.setWeight($0, exercise: log.exerciseID, set: set.id) }),
                            in: 0...400, step: model.equipment == .gym ? 2.5 : 1) {
                        Text(Format.kg(set.weightKg)).font(.metricSmall)
                    }
                    .accessibilityLabel("Weight")
                    .accessibilityValue(Format.kg(set.weightKg))
                }
                history(log, timed: timed)
                Button(action: onDone) {
                    Label("Done set", systemImage: "checkmark").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .card()
        }
    }

    @ViewBuilder private func history(_ log: ExerciseLog, timed: Bool) -> some View {
        let last = model.last(for: log.exerciseID)
        let target = model.target(for: log)
        if last != nil || target != nil {
            VStack(alignment: .leading, spacing: 4) {
                if let last {
                    Label("Last time \(Format.lastSets(last))", systemImage: "clock.arrow.circlepath")
                }
                if let target, target.reason != .start {
                    Label("Next \(Format.strengthTarget(target, isTimed: timed)) · \(Format.targetReason(target.reason))",
                          systemImage: "arrow.up.right")
                        .foregroundStyle(Theme.accent)
                }
            }
            .font(.monoCaption)
            .foregroundStyle(Theme.textSecondary)
        }
    }

    private func exerciseMenu(_ log: ExerciseLog) -> some View {
        Menu {
            Button { model.skip(model.currentIndex) } label: { Label("Skip exercise", systemImage: "forward") }
            let alternatives = model.alternatives(at: model.currentIndex)
            if !alternatives.isEmpty {
                Menu("Swap for") {
                    ForEach(alternatives) { exercise in
                        Button(exercise.variant(for: model.equipment).name) {
                            model.substitute(model.currentIndex, with: exercise.id)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Skip or swap this exercise")
    }
}

struct SessionExerciseList: View {
    let model: StrengthSessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("SESSION").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                .padding([.horizontal, .top], Theme.Spacing.md)
            ForEach(Array(model.exercises.enumerated()), id: \.element.id) { index, log in
                Button { model.select(index) } label: { row(index, log) }
                    .buttonStyle(.plain)
                if index < model.exercises.count - 1 { Divider().padding(.leading, Theme.Spacing.md) }
            }
        }
        .panel()
    }

    private func row(_ index: Int, _ log: ExerciseLog) -> some View {
        let name = StrengthLibrary.exercise(id: log.exerciseID)?.variant(for: model.equipment).name ?? log.exerciseID
        let skipped = log.skipped == true
        let replaced = log.replaces.flatMap { StrengthLibrary.exercise(id: $0)?.variant(for: model.equipment).name }
        return HStack(spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.rowTitle)
                    .strikethrough(skipped)
                    .foregroundStyle(skipped ? Theme.textSecondary : Theme.textPrimary)
                if skipped {
                    Text("Skipped").font(.caption).foregroundStyle(Theme.textSecondary)
                } else if let replaced {
                    Text("for \(replaced)").font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(log.sets) { set in
                    Circle()
                        .fill(set.completed ? Theme.success : Theme.subtleFill)
                        .frame(width: 8, height: 8)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(Theme.Spacing.md)
        .background(index == model.currentIndex ? Theme.subtleFill : .clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(log.sets.filter(\.completed).count) of \(log.sets.count) sets done\(skipped ? ", skipped" : "")")
        .accessibilityHint("Makes it the current exercise")
    }
}

struct FinishStrengthSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: StrengthSessionModel
    let onSave: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("How hard was it?", selection: Binding(get: { model.sessionRPE }, set: { model.rateSession($0) })) {
                        Text("Not rated").tag(Int?.none)
                        ForEach(1...10, id: \.self) { rpe in
                            Text("\(rpe) · \(Self.effortName(rpe))").tag(Int?.some(rpe))
                        }
                    }
                    .accessibilityLabel("Session effort")
                } footer: {
                    Text("Rate the whole session. It sets the load.")
                }
                Section("Notes") {
                    TextField("Notes", text: $model.notes, axis: .vertical).lineLimit(2...5)
                }
                Section {
                    LabeledContent("Sets", value: "\(model.completedSets) of \(model.totalSets)")
                    LabeledContent("Load", value: Format.tss(model.estimatedTSS()))
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Finish session")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        dismiss()
                        onSave()
                    }
                }
            }
        }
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
}
