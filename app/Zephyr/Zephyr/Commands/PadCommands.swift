// Commands/PadCommands.swift
// Zephyr
//
// The iPad's keyboard: the Mac's sidebar keys and Training menu, which iPadOS lists when ⌘ is held.

#if os(iOS)
import SwiftUI
import ZephyrKit

struct PadCommands: Commands {
    let riders: Riders

    private var app: AppSession { riders.session }

    var body: some Commands {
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
        }
        CommandMenu("Go") {
            ForEach(Array(AppTab.tabs(signedIn: app.isSignedIn, style: .padSidebar).enumerated()), id: \.element) { index, tab in
                Button(tab.title) { app.select(tab) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
    }
}
#endif
