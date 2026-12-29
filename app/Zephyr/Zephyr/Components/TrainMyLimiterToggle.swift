// Components/TrainMyLimiterToggle.swift
// Zephyr
//
// "Train my limiter": one setting shown on the rider profile card and in Shape your training. It runs for a block, then
// switches itself off with a note so the rider can turn it back on.

import SwiftUI
import ZephyrKit

struct TrainMyLimiterToggle: View {
    let limiter: PowerDimension?
    let isOn: Bool
    /// It switched itself off at the end of the last block.
    var ended = false
    let onChange: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Toggle(isOn: Binding(get: { isOn }, set: onChange)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Train my limiter").font(.rowTitle)
                    Text(caption).font(.caption).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityHint(caption)
            if ended && !isOn {
                Label(Self.endedNote, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static let endedNote = "Switched off when the last block ended. Turn it back on for another block on your limiter."

    var caption: String {
        guard let limiter else { return "Leans quality sessions towards your limiter once your profile shows one." }
        return "Leans quality sessions towards \(limiter.focus.phrase) for this block, within your plan's safety rules."
    }
}

#Preview("Train my limiter") {
    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
        TrainMyLimiterToggle(limiter: .map, isOn: true) { _ in }
        TrainMyLimiterToggle(limiter: .map, isOn: false, ended: true) { _ in }
        TrainMyLimiterToggle(limiter: nil, isOn: false) { _ in }
    }
    .card()
    .padding()
    .background(Theme.background)
}
