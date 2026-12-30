// Views/CustomSwapSheet.swift
// Zephyr
//
// Swapping a planned session for one of the rider's own workouts: pick one (or build one), see what changes against
// the plan, then swap.

import SwiftUI
import ZephyrKit

struct CustomSwapSheet: View {
    @Environment(AppSession.self) private var app
    @Environment(\.dismiss) private var dismiss
    let session: PlannedSession
    @State private var selectedID: String?
    @State private var builder: WorkoutBuilderModel?
    @State private var preview: CustomSwapPreview?
    @State private var swapping = false

    init(session: PlannedSession, selectedID: String? = nil) {
        self.session = session
        _selectedID = State(initialValue: selectedID)
    }

    private var templates: [WorkoutTemplate] { app.training.customTemplates }
    private var selected: WorkoutTemplate? { templates.first { $0.id == selectedID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    Text("Instead of \(session.title), \(Format.relativeDay(session.date).lowercased())")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    if templates.isEmpty {
                        EmptyStateView(systemImage: "square.and.pencil", title: "No workouts of your own yet",
                                       subtitle: "Build one and it can take this session's place.")
                    }
                    ForEach(templates) { template in
                        row(template)
                    }
                    if let preview {
                        SwapComparisonCard(preview: preview)
                    } else if selected != nil {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(Theme.Spacing.lg)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Swap for your own workout")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { builder = WorkoutBuilderModel() } label: { Label("New workout", systemImage: "plus") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Swap") {
                        guard let selected else { return }
                        swapping = true
                        Task {
                            let swapped = await app.training.swap(session, for: selected) != nil
                            swapping = false
                            guard swapped else { return }
                            Haptics.play(.success)
                            dismiss()
                        }
                    }
                    .disabled(selected == nil || swapping)
                    .plannerAction(app.training.canPlan)
                }
            }
            .task(id: selectedID) {
                preview = nil
                if let selected { preview = await app.training.swapPreview(selected, for: session) }
            }
            .sheet(item: $builder) { model in
                WorkoutBuilderView(model: model) { selectedID = $0.id }.sheetFrame(width: 620, height: 720)
            }
        }
    }

    private func row(_ template: WorkoutTemplate) -> some View {
        let isSelected = template.id == selectedID
        let variant = session.kind.variant ?? .indoor
        return Button { selectedID = template.id } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : template.category.symbol)
                        .foregroundStyle(isSelected ? Theme.accent : Theme.category(template.category))
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    Text(template.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("\(Format.minutes(template.durationMinutes(for: variant))) · \(Format.tss(template.tss(for: variant)))")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
                WorkoutProfileView(steps: template.steps, height: 28)
            }
            .card(padding: Theme.Spacing.md)
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(isSelected ? Theme.accent : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(template.name), \(template.category.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview("Custom swap") {
    let app = AppSession.preview()
    var template = WorkoutLibrary.templates(in: .vo2max)[0]
    template.id = "custom-preview"
    let workout = CustomWorkout(id: template.id, name: template.name, notation: template.notation, template: template)
    WorkoutLibrary.register([workout])
    let session = app.training.upcoming.first { $0.kind.isRide && !$0.isKey } ?? app.training.upcoming[0]
    return CustomSwapSheet(session: session, selectedID: workout.id).environment(app)
}
