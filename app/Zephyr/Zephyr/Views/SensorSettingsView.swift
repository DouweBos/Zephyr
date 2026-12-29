// Views/SensorSettingsView.swift
// Zephyr
//
// Settings' trainer and sensors page: pairing, each sensor's role, the power source, the smart fan, and hardware shifters.

import SwiftUI

struct SensorSettingsView: View {
    @Environment(AppSession.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                TrainerPairingView(trainer: app.trainer, roadFeel: app.trainerFeel) { app.setRoadFeel($0, strength: $1) }
                FanPairingView(fan: app.fan)
                if app.sharesMacWithRiders { RiderSensorsCard() }
                ShifterSettingsView(shifters: app.shifters)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Trainer and sensors")
    }
}

/// On a Mac shared by several riders: whether this rider rides with only their own sensors or any connected.
struct RiderSensorsCard: View {
    @Environment(AppSession.self) private var app
    @State private var sharesSensors: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Toggle("Use any connected sensors", isOn: Binding(get: { sharesSensors ?? app.sharesSensors }, set: { on in
                sharesSensors = on
                app.setSharesSensors(on)
            }))
            .font(.rowTitle)
            Text("Off, your heart-rate strap, power meter and cadence sensor connect when you start riding, and other riders' "
                 + "let go. The trainer and shifters belong to the Mac.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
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

#Preview("Rider sensors") {
    RiderSensorsCard()
        .padding()
        .environment(AppSession.preview())
}
