// Commands/ZephyrCommands.swift
// Zephyr
//
// The Mac's menus: training actions and navigation, all through AppSession.handle.

#if os(macOS)
import SwiftUI

struct ZephyrCommands: Commands {
    let app: AppSession
    let updater: AppUpdater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }
        CommandMenu("Training") {
            Button("Start Today's Ride") { app.perform(.startRide) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Start Today's Strength") { app.perform(.startStrength) }
            Divider()
            Button("Another Workout Today") { app.perform(.shuffleToday) }
            Button("Ease the Next Days") { app.perform(.replanTired) }
            Divider()
            Button("Import Rides") { app.perform(.importActivities) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Send Workouts") { app.perform(.sendWorkouts) }
            Button("Sync Now") { app.perform(.syncNow) }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Button("Refresh Weather") { app.perform(.refreshWeather) }
        }
        CommandGroup(after: .sidebar) {
            ForEach(Array(AppTab.tabs(signedIn: app.isSignedIn, compact: false).enumerated()), id: \.element) { index, tab in
                Button(tab.title) { app.select(tab) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            Divider()
        }
    }
}
#endif
