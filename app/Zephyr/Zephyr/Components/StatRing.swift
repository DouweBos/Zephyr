// Components/StatRing.swift
// Zephyr
//
// A small progress ring with a value inside and a label under it, for a row of dashboard stats.

import SwiftUI

struct StatRing: View {
    let label: String
    let value: String
    /// 0...1.
    let progress: Double
    var color: Color = Theme.accent
    var size: CGFloat = 64

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            ZStack {
                Circle().stroke(Theme.subtleFill, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: min(max(progress, 0), 1))
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value)
                    .font(.metricSmall)
                    .foregroundStyle(Theme.textPrimary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .padding(Theme.Spacing.sm)
            }
            .frame(width: size, height: size)
            Text(label.uppercased())
                .font(.sectionLabel)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

#Preview("Stat ring") {
    HStack {
        StatRing(label: "Week load", value: "64%", progress: 0.64)
        StatRing(label: "Block", value: "2/4", progress: 0.5, color: Theme.info)
        StatRing(label: "Remaining", value: "180", progress: 0.36, color: Theme.form)
    }
    .padding()
    .background(Theme.background)
}
