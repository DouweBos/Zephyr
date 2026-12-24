// DesignSystem/Banner.swift
// Zephyr
//
// Inline notice with an optional action, e.g. a failed connection.

import SwiftUI

struct Banner: View {
    enum Tone { case caution, negative, positive }

    let symbol: String
    let message: String
    var tone: Tone = .caution
    var actionTitle: String?
    var action: (() -> Void)?
    var onDismiss: (() -> Void)?

    private var color: Color {
        switch tone {
        case .caution: Theme.warning
        case .negative: Theme.danger
        case .positive: Theme.success
        }
    }

    private var fill: Color {
        switch tone {
        case .caution: Theme.warningFill
        case .negative: Theme.dangerFill
        case .positive: Theme.successFill
        }
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(message)
                .font(.callout)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(actionTitle, action: action).controlSize(.small)
            }
            if let onDismiss {
                Button(action: onDismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityLabel("Dismiss")
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
    }
}

#Preview {
    VStack {
        Banner(symbol: "exclamationmark.triangle.fill", message: "Couldn't reach the trainer.", tone: .negative,
               actionTitle: "Retry", action: {})
        Banner(symbol: "checkmark.circle.fill", message: "Connected to Strava.", tone: .positive, onDismiss: {})
    }
    .padding()
    .background(Theme.background)
}
