// Components/NudgeStepper.swift
// Zephyr
//
// One nudge: a title, minus and plus, and the step in plain words ("Less", "As planned", "Much harder").

import SwiftUI
import ZephyrKit

struct NudgeStepper: View {
    let title: String
    let value: Int
    let range: ClosedRange<Int>
    let label: String
    let onStep: (Int) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.md) {
                titleText
                Spacer(minLength: Theme.Spacing.sm)
                controls
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                titleText
                controls
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(label)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if value < range.upperBound { onStep(1) }
            case .decrement: if value > range.lowerBound { onStep(-1) }
            @unknown default: break
            }
        }
    }

    private var titleText: some View {
        Text(title).font(.rowTitle).foregroundStyle(Theme.textSecondary)
    }

    private var controls: some View {
        HStack(spacing: Theme.Spacing.sm) {
            stepButton("minus", delta: -1, enabled: value > range.lowerBound, label: "Less")
            Text(label)
                .font(.callout.weight(value == 0 ? .regular : .semibold))
                .foregroundStyle(value == 0 ? Theme.textSecondary : Theme.accent)
                .frame(minWidth: 96)
                .multilineTextAlignment(.center)
            stepButton("plus", delta: 1, enabled: value < range.upperBound, label: "More")
        }
    }

    private func stepButton(_ symbol: String, delta: Int, enabled: Bool, label: String) -> some View {
        Button { onStep(delta) } label: {
            Image(systemName: symbol)
                .font(.callout.weight(.semibold))
                .frame(width: 32, height: 28)
                .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Theme.textPrimary : Theme.textSecondary.opacity(0.4))
        .disabled(!enabled)
        .accessibilityLabel("\(label) \(title.lowercased())")
    }
}

#Preview("Nudge stepper") {
    VStack(spacing: Theme.Spacing.md) {
        NudgeStepper(title: "How much", value: 1, range: -2...2, label: "More") { _ in }
        NudgeStepper(title: "How hard", value: 0, range: -2...2, label: "As planned") { _ in }
        NudgeStepper(title: "How much", value: -2, range: -2...1, label: "None") { _ in }
    }
    .card()
    .padding()
    .background(Theme.background)
}
