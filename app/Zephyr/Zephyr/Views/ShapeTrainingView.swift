// Views/ShapeTrainingView.swift
// Zephyr
//
// "Shape your training": more or less of each kind of training, harder or easier sessions, for this block or until
// changed; applying re-plans from today and shows what changed and what the plan's rules held back.

import SwiftUI
import ZephyrKit

struct ShapeTrainingView: View {
    @Environment(AppSession.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// Presented as a sheet, it carries its own Done button.
    var isSheet = false

    private var model: ShapeTrainingModel { app.shaping }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                if app.training.isOffline { NeedsConnectionNote { Task { await app.training.refresh() } } }
                Text("Ask for more or less of a kind of training. Zephyr keeps your weekly load, rest days and recovery weeks, "
                     + "and tells you when a rule holds a nudge back.")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let changes = model.changes {
                    PlanChangesCard(changes: changes, notes: model.notes) { id in
                        dismiss()
                        app.showSession(id)
                    }
                }
                ForEach(ShapeTrainingModel.focuses(for: app.training.profile)) { focus in
                    NudgeFocusCard(focus: focus, model: model)
                }
                limiterCard
                durationCard
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Shape your training")
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Apply") { app.perform(.applyNudges) }
                    .disabled(!model.isDirty)
                    .plannerAction(app.training.canPlan)
                    .accessibilityHint("Re-plans from today with these nudges")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button { app.perform(.clearNudges) } label: { Label("Back to my focus", systemImage: "arrow.uturn.backward") }
                    .disabled(app.training.profile.trainingBias == nil)
                    .plannerAction(app.training.canPlan)
            }
        }
        .onAppear { model.load(app.training.profile) }
    }

    /// The same setting as on the rider profile card; it applies straight away, outside Apply.
    private var limiterCard: some View {
        TrainMyLimiterToggle(limiter: app.training.riderProfile.limiter, isOn: app.training.trainsLimiter,
                             ended: app.training.limiterEnded) { on in Task { await app.training.setTrainsLimiter(on) } }
            .plannerAction(app.training.canPlan)
            .card()
    }

    private var durationCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("How long").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            Picker("How long", selection: Binding(get: { model.duration }, set: { model.setDuration($0) })) {
                ForEach(ShapeTrainingModel.Duration.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(model.duration == .block ? "Your plan goes back to its focus when this four-week block ends."
                 : "Stays until you change it here.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }
}

private struct NudgeFocusCard: View {
    let focus: NudgeFocus
    let model: ShapeTrainingModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label(focus.title, systemImage: focus.symbol).font(.cardTitle).foregroundStyle(Theme.textPrimary)
            Text(focus.summary).font(.footnote).foregroundStyle(Theme.textSecondary)
            NudgeStepper(title: "How much", value: model.draft.amount(focus), range: focus.amountRange,
                         label: focus.amountLabel(model.draft.amount(focus))) { model.stepAmount(focus, by: $0) }
                .accessibilityLabel("\(focus.title), how much")
            if focus.hasIntensity {
                NudgeStepper(title: "How hard", value: model.draft.intensity(focus), range: TrainingBias.range,
                             label: NudgeFocus.intensityLabel(model.draft.intensity(focus))) { model.stepIntensity(focus, by: $0) }
                    .accessibilityLabel("\(focus.title), how hard")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

#Preview("Shape your training") {
    NavigationStack { ShapeTrainingView(isSheet: true) }.environment(AppSession.preview())
}
