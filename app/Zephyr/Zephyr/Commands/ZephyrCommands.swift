// Commands/ZephyrCommands.swift
// Zephyr
//
// The Mac's menus: training actions and navigation, all through AppSession.handle.

#if os(macOS)
import SwiftUI
import ZephyrKit

struct ZephyrCommands: Commands {
    let riders: Riders
    let updater: AppUpdater

    private var app: AppSession { riders.session }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
            Divider()
            riderCommands
        }
        CommandMenu("Training") {
            Button("Start Today's Ride") { app.perform(.startRide) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Start Today's Strength") { app.perform(.startStrength) }
            Divider()
            Group {
                Button("Another Workout Today") { app.perform(.shuffleToday) }
                Button("Ease the Next Days") { app.perform(.replanTired) }
            }
            .disabled(!app.training.canPlan)
            Divider()
            Button("Import Rides") { app.perform(.importActivities) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Send Workouts") { app.perform(.sendWorkouts) }
            Button("Sync Now") { app.perform(.syncNow) }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Button("Refresh Weather") { app.perform(.refreshWeather) }
            Divider()
            Button("Ask Claude About Today") {
                let today = app.training.todaysSessions.first
                app.askAssistant(about: today.map { .session(id: $0.id) } ?? .screen("today"),
                                 question: today == nil ? "What should I do today?" : nil)
            }
        }
        CommandMenu("Ride") {
            // M mutes in the ride itself; a bare key here would swallow typing elsewhere.
            Button(app.zephyrRide?.conditions.isMuted == true ? "Unmute Sound" : "Mute Sound") { app.perform(.toggleRideSound) }
                .disabled(app.zephyrRide == nil)
        }
        CommandGroup(after: .sidebar) {
            ForEach(Array(AppTab.tabs(signedIn: app.isSignedIn).enumerated()), id: \.element) { index, tab in
                Button(tab.title) { app.select(tab) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            Divider()
            Button(app.assistant.isPanelOpen ? "Hide Assistant" : "Show Assistant") { app.perform(.toggleAssistant) }
                .keyboardShortcut("a", modifiers: [.command, .control])
            Divider()
        }
    }

    /// Switching riders from the app menu, as the sidebar's switcher does; never mid-ride.
    @ViewBuilder private var riderCommands: some View {
        Menu("Switch Rider") {
            ForEach(riders.choices) { choice in
                Toggle(choice.rider.profile.displayName, isOn: Binding(
                    get: { choice.rider.id == riders.active?.id },
                    set: { _ in Task { await riders.switchTo(choice.rider) } }))
            }
        }
        .disabled(riders.isRiding || riders.riders.count < 2)
        Button("Add Rider") { riders.addRider() }
            .disabled(riders.isRiding)
    }
}
#endif
