// Views/StrengthSessionView.swift
// Zephyr
//
// The guided strength player: one exercise at a time with last time's numbers and the next target, the rest between
// sets, skip or swap, then the session's effort when it's saved.

import SwiftUI
import ZephyrKit

struct StrengthSessionView: View {
    @Environment(AppSession.self) private var app
    @State private var model: StrengthSessionModel
    @State private var finishing = false

    init(target: AppSession.StrengthSessionTarget, training: TrainingStore) {
        _model = State(initialValue: StrengthSessionModel(
            template: target.template, equipment: training.profile.equipment,
            history: training.activities, strength: training.strengthProgress))
    }

    init(model: StrengthSessionModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    StrengthPlayerHeader(model: model)
                    if let rest = model.rest {
                        RestTimerBar(rest: rest, next: nextUp, onExtend: { model.extendRest() }, onSkip: { model.endRest() })
                    } else if model.isComplete {
                        allDone
                    } else {
                        CurrentExerciseCard(model: model) {
                            model.completeCurrentSet()
                            Haptics.play(.success)
                            if model.isComplete { finishing = true }
                        }
                    }
                    SessionExerciseList(model: model)
                }
                .padding(Theme.Spacing.lg)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .task(id: model.rest?.endsAt) {
                guard let end = model.rest?.endsAt else { return }
                try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
                guard !Task.isCancelled, model.rest?.endsAt == end else { return }
                RestChime.play()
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
                    Button("Finish") { finishing = true }
                        .disabled(model.completedSets == 0)
                }
            }
            .sheet(isPresented: $finishing) {
                FinishStrengthSheet(model: model) { Task { await app.logStrength(model.log()) } }
                    .sheetFrame(width: 460, height: 480)
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 640)
        #endif
    }

    /// What comes after the rest: the current exercise's next set, or the next exercise's first.
    private var nextUp: String? {
        guard let log = model.currentExercise, let set = model.currentSetIndex,
              let exercise = StrengthLibrary.exercise(id: log.exerciseID) else { return nil }
        return "Next: \(exercise.variant(for: model.equipment).name), set \(set + 1) of \(log.sets.count)"
    }

    private var allDone: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image(systemName: "checkmark.circle.fill")
                .font(.largeTitle)
                .foregroundStyle(Theme.success)
                .accessibilityHidden(true)
            Text("Every set done").font(.cardTitle)
            Button("Finish session") { finishing = true }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}

#Preview("Strength player") {
    let app = AppSession.preview()
    let template = StrengthLibrary.sessions[0]
    let first = template.exercises[0].exerciseID
    let answer = StrengthAnswer(
        equipment: .gym,
        last: [first: .init(performedAt: .now.addingTimeInterval(-4 * 86_400), templateID: template.id, isTimed: false,
                            sets: [.init(reps: 8, weightKg: 60), .init(reps: 8, weightKg: 60), .init(reps: 7, weightKg: 60)])],
        next: [template.id: [first: .init(reps: 6, weightKg: 62.5, reason: .addWeight)]])
    let model = StrengthSessionModel(template: template, equipment: .gym, history: [], strength: answer)
    return StrengthSessionView(model: model).environment(app)
}

#Preview("Strength player, resting") {
    let app = AppSession.preview()
    let model = StrengthSessionModel(template: StrengthLibrary.sessions[0], equipment: .home, history: [])
    model.completeCurrentSet()
    return StrengthSessionView(model: model).environment(app)
}
