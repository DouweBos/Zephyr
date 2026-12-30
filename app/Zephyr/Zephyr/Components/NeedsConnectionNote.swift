// Components/NeedsConnectionNote.swift
// Zephyr
//
// Offline, planner actions stay on screen but disabled; this line says why, once per screen, and the modifier disables them.

import SwiftUI

struct NeedsConnectionNote: View {
    var onRetry: (() -> Void)?

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Label(TrainingStore.needsConnectionTitle, systemImage: "wifi.slash")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityLabel(TrainingStore.needsConnection)
            Spacer(minLength: 0)
            if let onRetry {
                Button("Try again", action: onRetry)
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                    .accessibilityLabel("Try reaching Zephyr again")
            }
        }
    }
}

extension View {
    /// A planner action (move, swap, ease, shape, another like this, make longer, re-plan): disabled while it can't be asked.
    func plannerAction(_ canPlan: Bool) -> some View {
        disabled(!canPlan).help(canPlan ? "" : TrainingStore.needsConnection)
    }
}

#Preview("Needs a connection") {
    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
        NeedsConnectionNote(onRetry: {})
        Button("Another workout like this") {}.plannerAction(false).buttonStyle(.bordered)
    }
    .padding()
    .background(Theme.background)
}
