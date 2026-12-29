// Views/OnboardingConnectStep.swift
// Zephyr
//
// Onboarding's step before the first plan: connect Strava so the plan starts from real fitness, and on iPhone let
// Health count in readiness.

import AuthenticationServices
import SwiftUI
import ZephyrKit

struct OnboardingConnectStep: View {
    @Environment(AppSession.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var connecting = false

    private var strava: ProviderConnection? { app.connections.provider(.strava) }
    private var stravaConnected: Bool { strava?.status.isConnected == true }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Start from your real fitness").font(.pageTitle)
            Text(Self.detail).foregroundStyle(Theme.textSecondary)
        }
        stravaCard
        if app.health.isAvailable { healthCard }
        Text("Both are optional, and you can connect later in \(Self.later).")
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
    }

    static let detail = "Connect Strava before Zephyr builds your plan: your recent rides set your FTP, fitness and the first "
        + "week's load instead of a guess."

    private var stravaCard: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "figure.outdoor.cycle")
                .font(.title2)
                .foregroundStyle(Theme.accent)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Strava").font(.rowTitle)
                Text(stravaStatus).font(.caption).foregroundStyle(stravaConnected ? Theme.success : Theme.textSecondary)
            }
            Spacer()
            if connecting || app.connections.isImporting {
                ProgressView().controlSize(.small)
            } else if stravaConnected {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success).accessibilityLabel("Connected")
            } else {
                Button("Connect Strava", action: connect)
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Connect Strava")
            }
        }
        .card()
    }

    private var stravaStatus: String {
        if app.connections.isImporting { return "Importing your rides" }
        guard stravaConnected else { return "Imports your rides and their power" }
        let rides = app.training.activities.filter { $0.sport.isRide }.count
        return "Connected · \(rides) \(rides == 1 ? "ride" : "rides") · FTP \(Int(app.training.ftp.rounded())) W"
    }

    private var healthCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Toggle(isOn: Binding(get: { app.health.isEnabled }, set: { on in Task { await app.health.setEnabled(on) } })) {
                Label("Use Health in readiness", systemImage: "heart.text.square")
                    .font(.rowTitle)
            }
            Text("HRV, resting heart rate and sleep from your watch or ring tune each morning's readiness. Readings stay on "
                 + "your iPhone; only a daily summary syncs.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private func connect() {
        connecting = true
        Task {
            defer { connecting = false }
            await app.connections.connect(.strava, webAuth: webAuth)
            if let message = app.connections.message {
                app.show(message)
                app.connections.dismissMessage()
            }
        }
    }

    #if os(macOS)
    private static let later = "Connections"
    #else
    private static let later = "Settings, Connections"
    #endif
}

#Preview("Onboarding connect") {
    ScrollView {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) { OnboardingConnectStep() }.padding()
    }
    .background(Theme.background)
    .environment(AppSession.preview(onboarded: false))
}
