// Components/ActiveNudgeLine.swift
// Zephyr
//
// One line on Today saying the plan is nudged, and until when; it opens Shape your training.

import SwiftUI
import ZephyrKit

struct ActiveNudgeLine: View {
    let bias: TrainingBias

    private var until: String? {
        bias.nudges.values.compactMap(\.until).min().map { "until \($0.formatted(.dateTime.day().month(.abbreviated)))" }
    }

    var body: some View {
        if let summary = bias.summary {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "slider.horizontal.3").foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text([summary, until].compactMap(\.self).joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Plan nudged: \(summary)\(until.map { ", \($0)" } ?? "")")
            .accessibilityHint("Opens Shape your training")
        }
    }
}

#Preview("Active nudge line") {
    var bias = TrainingBias()
    bias.setAmount(1, for: .threshold)
    bias.setIntensity(1, for: .vo2max)
    bias.setUntil(.now.addingTimeInterval(14 * 86_400))
    return ActiveNudgeLine(bias: bias)
        .padding()
        .background(Theme.background)
}
