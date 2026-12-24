// Components/ReadinessCard.swift
// Zephyr
//
// Today's readiness: a score, a one-line verdict, and the reasons behind it.

import SwiftUI
import ZephyrKit

struct ReadinessCard: View {
    let readiness: Readiness?

    var body: some View {
        Group {
            if let readiness { content(readiness) } else { empty }
        }
        .card()
    }

    private func content(_ readiness: Readiness) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.lg) {
                StatRing(label: "Readiness", value: "\(readiness.score)", progress: Double(readiness.score) / 100,
                         color: Self.color(readiness.level), size: 72)
                    .fixedSize()
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(readiness.headline).font(.cardTitle).foregroundStyle(Theme.textPrimary)
                    Text(readiness.advice).font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.sm) { chips(readiness) }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) { chips(readiness) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func chips(_ readiness: Readiness) -> some View {
        ForEach(readiness.factors, id: \.title) { factor in
            HStack(spacing: Theme.Spacing.xs) {
                Text(factor.title).font(.caption.weight(.semibold))
                Text(factor.detail).font(.caption)
                Text(factor.points >= 0 ? "+\(factor.points)" : "\(factor.points)")
                    .font(.monoCaption)
                    .foregroundStyle(factor.points >= 0 ? Theme.success : Theme.danger)
            }
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, Theme.Spacing.xs)
            .background(Theme.subtleFill, in: Capsule())
        }
    }

    private var empty: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.title2)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Readiness").font(.cardTitle)
                Text("Two weeks of rides and Zephyr can tell how ready you are each day.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    static func color(_ level: Readiness.Level) -> Color {
        switch level {
        case .ready: Theme.success
        case .steady: Theme.warning
        case .recover: Theme.danger
        }
    }
}

#Preview("Readiness") {
    let app = AppSession.preview()
    VStack {
        ReadinessCard(readiness: app.training.readiness)
        ReadinessCard(readiness: nil)
    }
    .padding()
    .background(Theme.background)
}
