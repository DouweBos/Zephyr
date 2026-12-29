// Ride/Remote/CompanionControls.swift
// Zephyr
//
// The companion's floating control bar and its workout picker. ERG/SIM shows only in a workout: riding free the road
// always sets the resistance, and a pace partner never touches the trainer.

import SwiftUI
import ZephyrKit

struct CompanionControlBar: View {
    let status: RideRemoteStatus
    let partners: [PacePartner]
    let tap: (RideRemoteCommand, Haptics.Kind) -> Void
    let workouts: () -> Void
    @State private var confirmsFinish = false

    var body: some View {
        Group {
            if status.phase == .ready {
                // In the pen the gun starts the ride, not the rider.
                if (status.event?.penSeconds ?? 0) <= 0 {
                    Button { tap(.start, .success) } label: {
                        Label("Start riding", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(Theme.Spacing.sm)
                }
            } else {
                HStack(spacing: Theme.Spacing.sm) {
                    GlassIconButton(symbol: status.phase == .paused ? "play.fill" : "pause.fill",
                                    label: status.phase == .paused ? "Resume" : "Pause") { tap(.togglePause, .step) }
                    GlassIconButton(symbol: "flag", label: "New lap") { tap(.lap, .step) }
                    if status.interval != nil {
                        GlassIconButton(symbol: "forward.end.fill", label: "Skip interval") { tap(.skipInterval, .step) }
                        GlassIconButton(symbol: status.isErg ? "lock.fill" : "lock.open",
                                        label: status.isErg ? "Ride the road (SIM)" : "Hold the target (ERG)",
                                        isOn: status.isErg) { tap(.toggleErg, .tap) }
                    }
                    more
                    // Asked from the button, so the question points at what was tapped.
                    GlassIconButton(symbol: "stop.fill", label: "End ride", tint: Theme.danger.opacity(0.25)) { confirmsFinish = true }
                        .confirmationDialog("End this ride?", isPresented: $confirmsFinish, titleVisibility: .visible) {
                            Button("End ride", role: .destructive) { tap(.finish, .success) }
                            Button("Keep riding", role: .cancel) {}
                        } message: {
                            Text("The Mac saves it once it's longer than a minute.")
                        }
                }
                .padding(Theme.Spacing.xs)
            }
        }
        .glass(in: Capsule())
    }

    private var more: some View {
        Menu {
            if status.interval != nil {
                Section("Target") {
                    Button { tap(.harder, .tap) } label: { Label("Raise the target 5%", systemImage: "plus") }
                    Button { tap(.easier, .tap) } label: { Label("Lower the target 5%", systemImage: "minus") }
                    Button { tap(.extendInterval, .tap) } label: { Label("A minute more on this interval", systemImage: "goforward.60") }
                }
            }
            Button(action: workouts) {
                Label(status.inWorkout == true ? "Workout or free ride" : "Start a workout", systemImage: "list.bullet.rectangle")
            }
            if let difficulty = status.trainerDifficulty {
                Section("Trainer difficulty") {
                    ForEach([0, 25, 50, 75, 100], id: \.self) { percent in
                        Button { tap(.trainerDifficulty(percent), .tap) } label: {
                            let title = "\(percent)%" + (percent == 50 ? " (default)" : "")
                            if percent == difficulty { Label(title, systemImage: "checkmark") } else { Text(title) }
                        }
                    }
                }
            }
            if let camera = status.camera {
                Section("Camera") {
                    Button { tap(.snapPhoto, .tap) } label: { Label("Take a photo", systemImage: "camera.aperture") }
                    ForEach(RideCamera.allCases, id: \.self) { choice in
                        Button { tap(.camera(choice), .tap) } label: {
                            Label(choice.title, systemImage: choice == camera ? "checkmark" : choice.symbol)
                        }
                    }
                }
            }
            if let fan = status.fanMode {
                Section(status.fanPercent.map { "Fan, \($0 > 0 ? "\($0)%" : "off")" } ?? "Fan") {
                    ForEach(FanMode.allCases, id: \.self) { mode in
                        Button { tap(.fanMode(mode), .tap) } label: {
                            Label(mode.title, systemImage: mode == fan ? "checkmark" : mode.symbol)
                        }
                    }
                }
            }
            if status.canChangePartner == true, !partners.isEmpty {
                Section("Ride with") {
                    ForEach(partners) { partner in
                        Button { tap(.pacePartner(partner.pace), .tap) } label: {
                            let title = "\(partner.name), \(partner.pace.title) \(String(format: "%.1f", partner.wattsPerKg)) W/kg"
                            if partner.name == status.partner?.name { Label(title, systemImage: "checkmark") } else { Text(title) }
                        }
                    }
                }
            }
        } label: {
            GlassIcon(symbol: "ellipsis", size: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("More")
    }
}

/// Today's planned ride or any library workout to start from here on the Mac, or back to free riding.
struct CompanionWorkoutPicker: View {
    let todaysWorkout: String?
    let inWorkout: Bool
    let choose: (RideRemoteCommand) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var category: WorkoutCategory = .endurance

    var body: some View {
        NavigationStack {
            List {
                if inWorkout {
                    Section {
                        Button { pick(.freeRide) } label: { Label("Back to free ride", systemImage: "road.lanes") }
                    } footer: {
                        Text("The workout so far is kept and counts in your plan; the trainer eases onto the road.")
                    }
                } else {
                    if let todaysWorkout {
                        Section("Today's ride") {
                            Button { pick(.startTodaysWorkout) } label: { Label(todaysWorkout, systemImage: "calendar") }
                        }
                    }
                    Section {
                        Picker("Category", selection: $category) {
                            ForEach(WorkoutCategory.allCases.filter { $0 != .test }) { Text($0.title).tag($0) }
                        }
                        ForEach(WorkoutLibrary.families.filter { $0.category == category }) { template in
                            Button { pick(.startWorkout(template.id)) } label: { row(template) }
                        }
                    } footer: {
                        Text("Starts from here in ERG; the trainer eases from what you're riding onto the first target.")
                    }
                }
            }
            .navigationTitle(inWorkout ? "Workout" : "Start a workout")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .tint(Theme.accent)
    }

    private func row(_ template: WorkoutTemplate) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: template.category.symbol).foregroundStyle(Theme.category(template.category)).frame(width: 24)
                .accessibilityHidden(true)
            Text(template.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
            Spacer()
            Text(Format.indoorLength(template)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func pick(_ command: RideRemoteCommand) {
        choose(command)
        dismiss()
    }
}

#Preview("Companion control bar") {
    VStack(spacing: Theme.Spacing.lg) {
        CompanionControlBar(status: .companionPreview, partners: PacePartner.partners(ftp: 250, kg: 70),
                            tap: { _, _ in }, workouts: {})
        CompanionControlBar(status: RideRemoteStatus(title: "Polder Loop", phase: .ready), partners: [],
                            tap: { _, _ in }, workouts: {})
    }
    .padding()
    .background(Theme.background)
}

#Preview("Companion workout picker") {
    CompanionWorkoutPicker(todaysWorkout: "Upper Endurance 5×8", inWorkout: false) { _ in }
}
