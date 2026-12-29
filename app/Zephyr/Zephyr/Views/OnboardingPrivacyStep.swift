// Views/OnboardingPrivacyStep.swift
// Zephyr
//
// Onboarding's one-time telemetry choice, in Argus's words: "Just count me" or "Share anonymous data".

import SwiftUI
import ZephyrKit

enum PrivacyCopy {
    static let settingsFooter = "Off, Zephyr sends one anonymous heartbeat per launch so we can count installs. On, it also sends "
        + "which screens you open, which actions you take, and crash reports — never your name, email, rides, power, heart rate, "
        + "location, health data or plan."
}

struct OnboardingPrivacyStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Help improve Zephyr").font(.pageTitle)
            Text("Pick how much you want to share. You can change this any time in Settings, under Privacy.")
                .foregroundStyle(Theme.textSecondary)
        }
        choice("Just count me", [
            "One event per launch: a random install id and the app version, nothing else.",
            "This is the minimum; Zephyr always sends this heartbeat."
        ])
        choice("Share anonymous data", [
            "App version, system version and device model.",
            "Which screens you open and which actions you take.",
            "Crashes and errors, with file paths stripped out."
        ])
        choice("What we never collect", [
            "Your name, email or anything that identifies you or your devices.",
            "Your rides, power, heart rate, location, Health data, files or plan."
        ])
    }

    private func choice(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title).font(.rowTitle)
            ForEach(lines, id: \.self) { Text($0).font(.subheadline).foregroundStyle(Theme.textSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

#Preview("Onboarding, privacy step") {
    ScrollView {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) { OnboardingPrivacyStep() }.padding(Theme.Spacing.xl)
    }
    .background(Theme.background)
}
