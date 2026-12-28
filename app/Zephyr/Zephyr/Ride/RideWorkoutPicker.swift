// Ride/RideWorkoutPicker.swift
// Zephyr
//
// Mid-ride, from the controls: today's planned ride or any library workout to start from here, or back to free riding.
// The trainer eases across either way.

import SwiftUI
import ZephyrKit

struct RideWorkoutPicker: View {
    /// Today's planned ride, which counts in the plan when it's started here.
    let today: (template: WorkoutTemplate, session: PlannedSession)?
    let isRidingWorkout: Bool
    let start: (WorkoutTemplate, PlannedSession?) -> Void
    let dropToFreeRide: () -> Void
    let close: () -> Void
    @State private var category: WorkoutCategory = .endurance

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text(isRidingWorkout ? "Workout" : "Start a workout").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                Spacer()
                GlassIconButton(symbol: "xmark", label: "Close", size: 32, action: close)
            }
            if isRidingWorkout {
                Button(action: dropToFreeRide) {
                    Label("Back to free ride", systemImage: "road.lanes").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Text("The workout so far is kept and counts in your plan; the trainer eases onto the road over a few seconds.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if let today { row(today.template, label: "Today's ride", session: today.session) }
                Picker("Category", selection: $category) {
                    ForEach(WorkoutCategory.allCases.filter { $0 != .test }) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                ScrollView {
                    VStack(spacing: Theme.Spacing.sm) {
                        ForEach(WorkoutLibrary.families.filter { $0.category == category }) { row($0, label: nil, session: nil) }
                    }
                }
                .frame(maxHeight: 320)
                Text("Starts from here in ERG; the trainer eases from what you're riding onto the first target.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(width: 420)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .onAppear { if let today { category = today.template.category } }
    }

    private func row(_ template: WorkoutTemplate, label: String?, session: PlannedSession?) -> some View {
        Button { start(template, session) } label: {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: template.category.symbol)
                    .foregroundStyle(Theme.category(template.category))
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if let label { Text(label.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary) }
                    Text(template.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                }
                Spacer()
                Text(Format.indoorLength(template)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                Image(systemName: "play.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            .padding(Theme.Spacing.sm)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start \(template.name), \(Format.indoorLength(template))\(label.map { ", \($0)" } ?? "")")
    }
}

#Preview("Ride workout picker") {
    RideWorkoutPicker(today: nil, isRidingWorkout: false, start: { _, _ in }, dropToFreeRide: {}, close: {})
        .padding()
        .background(Theme.World.sky)
}

#Preview("Ride workout picker, riding a workout") {
    RideWorkoutPicker(today: nil, isRidingWorkout: true, start: { _, _ in }, dropToFreeRide: {}, close: {})
        .padding()
        .background(Theme.World.sky)
}
