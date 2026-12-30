// Views/WorkoutBuilderView.swift
// Zephyr
//
// The workout builder: Zwift-style blocks under a live profile with the load, IF and kind of workout the backend reads
// them as.

import SwiftUI
import ZephyrKit

struct WorkoutBuilderView: View {
    @Environment(AppSession.self) private var app
    @Environment(\.dismiss) private var dismiss
    let model: WorkoutBuilderModel
    var onSave: (CustomWorkout) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                WorkoutBuilderSummary(model: model, ftp: app.training.ftp)
                    .padding([.horizontal, .top], Theme.Spacing.lg)
                    .padding(.bottom, Theme.Spacing.sm)
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        details
                        ForEach(model.blocks) { block in
                            WorkoutBlockEditor(block: block, model: model, ftp: app.training.ftp)
                        }
                        if model.isReading {
                            ProgressView("Opening the workout").frame(maxWidth: .infinity)
                        } else if model.blocks.isEmpty {
                            Text("Add a block to start.").font(.subheadline).foregroundStyle(Theme.textSecondary)
                        }
                        addBar
                    }
                    .padding(Theme.Spacing.lg)
                }
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
            .navigationTitle(model.isNew ? "New workout" : "Edit workout")
            // The backend reads the blocks a moment after the last change.
            .task(id: model.blocks) {
                if !model.isReading { try? await Task.sleep(for: .milliseconds(250)) }
                guard !Task.isCancelled else { return }
                await model.refreshPreview(app.training)
            }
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

    private var details: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            TextField("Name", text: Binding(get: { model.name }, set: { model.rename($0) }))
                .font(.cardTitle)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Workout name")
            TextField("Notes (optional)", text: Binding(get: { model.notes }, set: { model.setNotes($0) }), axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Notes")
        }
    }

    private var addBar: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("ADD A BLOCK").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: Theme.Spacing.sm)], spacing: Theme.Spacing.sm) {
                ForEach(WorkoutBlock.Kind.allCases, id: \.self) { kind in
                    Button { model.add(kind) } label: {
                        Label(kind.title, systemImage: kind.symbol).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Add \(kind.title.lowercased())")
                }
            }
        }
        .padding(.top, Theme.Spacing.sm)
    }
}

extension View {
    /// A sheet's size on the Mac, where it would otherwise shrink to its content; the iPhone fills the screen.
    func sheetFrame(width: CGFloat, height: CGFloat) -> some View {
        #if os(macOS)
        frame(minWidth: width, minHeight: height)
        #else
        self
        #endif
    }
}

/// The builder's live read-out: the profile and what the blocks add up to at the rider's FTP.
struct WorkoutBuilderSummary: View {
    let model: WorkoutBuilderModel
    let ftp: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            WorkoutProfileView(steps: model.steps, height: 72)
                .accessibilityLabel("Workout profile")
            if let template = model.template {
                ViewThatFits {
                    HStack(spacing: Theme.Spacing.xl) { tiles(template) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), alignment: .leading)], alignment: .leading) { tiles(template) }
                }
                Text("Targets are % of FTP, so it follows your FTP; watts shown at \(Int(ftp.rounded())) W.")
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
}

#Preview("Workout builder") {
    WorkoutBuilderView(model: WorkoutBuilderModel()).environment(AppSession.preview())
}

#Preview("Workout builder, editing a copy") {
    WorkoutBuilderView(model: WorkoutBuilderModel(copying: WorkoutLibrary.templates(in: .vo2max)[0]))
        .environment(AppSession.preview())
}
