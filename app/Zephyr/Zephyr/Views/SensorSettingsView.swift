// Views/SensorSettingsView.swift
// Zephyr
//
// Settings' trainer and sensors page: pairing, each sensor's role, the power source, and hardware shifters.

import SwiftUI

struct SensorSettingsView: View {
    @Environment(AppSession.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                TrainerPairingView(trainer: app.trainer)
                ShifterSettingsView(shifters: app.shifters)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Trainer and sensors")
    }
}

#if os(macOS)
/// `-ZephyrSettingsPage`: Settings is its own window on the Mac, opened once the main window is up.
struct OpensSettingsAtLaunch: ViewModifier {
    @Environment(\.openSettings) private var openSettings

    func body(content: Content) -> some View {
        content.task { if LaunchOptions.settingsPage != nil { openSettings() } }
    }
}
#endif

#Preview("Trainer and sensors") {
    NavigationStack { SensorSettingsView() }
        .environment(AppSession.preview())
}
