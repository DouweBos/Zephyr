// Views/Assistant/ClaudeOnboardingStep.swift
// Zephyr
//
// Onboarding's last, optional step on the Mac: add a Claude account for the assistant, or carry on without one.

#if os(macOS)
import SwiftUI
import ZephyrKit

struct ClaudeOnboardingStep: View {
    @Environment(AppSession.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Ask Claude about your training").font(.pageTitle)
            Text("Optional. Claude can explain why your plan changed, find a workout, or move a session, always through "
                 + "Zephyr's planner. It runs on this Mac with a Claude account you add here, never the Claude login already on it.")
                .foregroundStyle(Theme.textSecondary)
        }
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if let account = app.assistant.activeAccount {
                Label("Signed in as \(account.displayName)", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
            } else {
                Button("Add Claude Account", systemImage: "sparkles") { app.assistant.beginAddAccount(from: .onboarding) }
                    .disabled(!app.assistant.canAddAccount)
                Text("You can add one later in Settings › Claude.").font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .claudeLoginSheet(from: .onboarding)
    }
}

#Preview("Claude onboarding step") {
    VStack(alignment: .leading, spacing: Theme.Spacing.lg) { ClaudeOnboardingStep() }
        .padding()
        .environment(AppSession.preview(claudeAccount: false))
}
#endif
