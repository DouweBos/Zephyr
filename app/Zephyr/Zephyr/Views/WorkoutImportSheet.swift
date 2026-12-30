// Views/WorkoutImportSheet.swift
// Zephyr
//
// The preview of an imported workout file: its profile, length and load, the name and notes to save it under, what
// couldn't be kept as written, and its steps. Save adds it to Your workouts.

import SwiftUI
import ZephyrKit

struct WorkoutImportSheet: View {
    @Environment(AppSession.self) private var app
    @Environment(\.dismiss) private var dismiss
    let model: WorkoutImportModel
    var onSave: (CustomWorkout) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    summary
                    details
                    mapping
                    if let template = model.template {
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            Text("STEP BY STEP").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                            WorkoutBreakdownView(breakdown: WorkoutBreakdown(template: template), ftp: app.training.ftp,
                                                 thresholdHeartRate: app.training.profile.thresholdHeartRate)
                        }
                        .card(padding: Theme.Spacing.md)
                    }
                }
                .padding(Theme.Spacing.lg)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Import workout")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let workout = model.workout
                        Task {
                            await app.training.saveCustomWorkout(workout)
                            onSave(workout)
                            dismiss()
                        }
                    }
                    .disabled(!model.canSave)
                }
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label {
                Text("\(model.imported.format.title) · \(model.imported.fileName)").lineLimit(1).truncationMode(.middle)
            } icon: {
                Image(systemName: "doc.text")
            }
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            WorkoutProfileView(steps: model.template?.steps ?? [], height: 72)
                .accessibilityLabel("Workout profile")
            if let template = model.template {
                ViewThatFits {
                    HStack(spacing: Theme.Spacing.xl) { tiles(template) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), alignment: .leading)], alignment: .leading) { tiles(template) }
                }
                Text("Targets are % of FTP, so it follows your FTP; watts shown at \(Int(app.training.ftp.rounded())) W.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .card(padding: Theme.Spacing.md)
    }

    @ViewBuilder private func tiles(_ template: WorkoutTemplate) -> some View {
        MetricTile(label: "Duration", value: Format.minutes(template.durationMinutes(for: .indoor)))
        MetricTile(label: "Load", value: Format.tss(template.tss(for: .indoor)))
        MetricTile(label: "IF", value: String(format: "%.2f", template.intensityFactor(for: .indoor)))
        MetricTile(label: "Kind", value: template.kindTitle, color: Theme.category(template.category))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            TextField("Name", text: Binding(get: { model.name }, set: { model.rename($0) }))
                .font(.cardTitle)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Workout name")
            TextField("Notes (optional)", text: Binding(get: { model.notes }, set: { model.setNotes($0) }), axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Notes")
            Text("Saved to Your workouts, where you can edit it, swap it into your plan and ride it.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    /// Everything the file asked for that Zephyr rides differently, or a line that it all came across.
    @ViewBuilder private var mapping: some View {
        if model.imported.notes.isEmpty {
            Label("Every step came across as written.", systemImage: "checkmark.circle")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .symbolRenderingMode(.monochrome)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text("NOT KEPT AS WRITTEN").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                ForEach(model.imported.notes, id: \.self) { note in
                    Label {
                        Text(note).font(.callout).foregroundStyle(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                    }
                }
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.warningFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        }
    }
}

/// Presents a workout file's import preview and, when its open steps were given a length, the builder on the saved
/// workout once the preview has gone.
struct WorkoutImportPresenter: ViewModifier {
    @Binding var importing: WorkoutImportModel?
    @State private var pendingBuilder: WorkoutBuilderModel?
    @State private var builder: WorkoutBuilderModel?

    func body(content: Content) -> some View {
        content
            .sheet(item: $importing, onDismiss: showPendingBuilder) { model in
                WorkoutImportSheet(model: model) { pendingBuilder = model.builderAfterSave($0) }
                    .sheetFrame(width: 620, height: 720)
            }
            .sheet(item: $builder) { WorkoutBuilderView(model: $0).sheetFrame(width: 620, height: 720) }
    }

    private func showPendingBuilder() {
        builder = pendingBuilder
        pendingBuilder = nil
    }
}

extension View {
    func workoutImport(_ importing: Binding<WorkoutImportModel?>) -> some View {
        modifier(WorkoutImportPresenter(importing: importing))
    }
}

extension WorkoutImport {
    /// A catalog workout stands in for the backend's read of a preview's file, so it shows a profile and numbers.
    private static func read(_ workout: CustomWorkout, like id: String) -> WorkoutPreview? {
        WorkoutLibrary.template(id: id).map { WorkoutPreview(notation: workout.notation, blocks: [], workout: $0) }
    }

    /// Stand-ins for previews: a Zwift file that came across whole and a FIT file with targets ridden differently.
    static var previewZwift: WorkoutImport {
        let workout = CustomWorkout(
            id: "custom-preview-zwift", name: "Over-unders",
            notation: "wu10@25-75 5@~60{Spin it up} 3x(8@95{Settle in}, 2@108, 4@55) cd8@65-40",
            notes: "Three sets of 8/2 over-unders.")
        return WorkoutImport(format: .zwo, fileName: "Over-unders.zwo", notes: [], workout: workout, preview: read(workout, like: "ss-3x12"))
    }

    static var previewFIT: WorkoutImport {
        let workout = CustomWorkout(
            id: "custom-preview-fit", name: "FIT over-unders",
            notation: "10@56-75 5@88-92r90{Tempo. Smooth} 4x(4@120-124{Over}, 3@~50) 5@~60r100 10@~65{Heart rate zone 2} 5@40-60",
            notes: "Tempo, then by feel and heart rate.")
        return WorkoutImport(
            format: .fit, fileName: "FIT over-unders.fit",
            notes: ["Step 6 runs until you press lap; it's 5 min here.",
                    "Step 7 has a heart-rate target; it's a free ride at an expected 65%."],
            adjustedOpenSteps: true, workout: workout, preview: read(workout, like: "vo2-5x4"))
    }
}

#Preview("Workout import, Zwift") {
    let app = AppSession.preview()
    WorkoutImportSheet(model: WorkoutImportModel(.previewZwift)).environment(app)
}

#Preview("Workout import, FIT with notes") {
    let app = AppSession.preview()
    WorkoutImportSheet(model: WorkoutImportModel(.previewFIT)).environment(app)
}
