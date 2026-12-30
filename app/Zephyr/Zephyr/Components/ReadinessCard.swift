// Components/ReadinessCard.swift
// Zephyr
//
// Today's readiness: a score, a one-line verdict, the reasons behind it, and the rider's check-in.

import SwiftUI
import ZephyrKit

struct ReadinessCard: View {
    let readiness: Readiness?
    var feeling: Feeling?
    var onCheckIn: (Feeling) -> Void = { _ in }
    var soreness: Soreness?
    var onSoreness: (Soreness) -> Void = { _ in }
    /// Set on an iPhone with Health off: the card links to Settings' Health section.
    var onOpenHealth: (() -> Void)?
    /// The break the rider checked in, while it lasts.
    var spell: PlanBreak?
    var onBreak: (BreakReason) -> Void = { _ in }
    var onBack: () -> Void = {}
    var canPlan = true
    /// Opens Health's settings from the Health chips.
    var onHealth: (() -> Void)?

    var body: some View {
        Group {
            if let readiness { content(readiness) } else { empty }
        }
        .card()
    }

    private func content(_ readiness: Readiness) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            summary(readiness)
            if spell == nil { checkIn }
            if let onOpenHealth {
                Button(action: onOpenHealth) {
                    Label("Add HRV, resting heart rate and sleep from Health", systemImage: "heart.text.square")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
            }
            breakRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func summary(_ readiness: Readiness) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.lg) {
                StatRing(label: "Readiness", value: "\(readiness.score)", progress: Double(readiness.score) / 100,
                         color: Self.color(readiness.level), size: 72)
                    .fixedSize()
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(readiness.headline).font(.cardTitle).foregroundStyle(Theme.textPrimary)
                    Text(readiness.advice).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    Text(readiness.source)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.sm) { chips(readiness) }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) { chips(readiness) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Health settings") { onHealth?() }
    }

    // How the rider feels is the best-supported readiness signal; load alone misses sleep, illness and stress.
    private var checkIn: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("How do you feel?").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.sm) { feelingButtons }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) { feelingButtons }
            }
            // Soreness follows the feeling answer, so the morning starts with one question.
            if feeling != nil {
                Text("How sore are you?").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Spacing.sm) { sorenessButtons }
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) { sorenessButtons }
                }
            }
        }
    }

    @ViewBuilder private var feelingButtons: some View {
        ForEach(Feeling.allCases, id: \.self) { option in
            answer(option.title, selected: option == feeling, label: "Feeling \(option.title)") { onCheckIn(option) }
        }
    }

    @ViewBuilder private var sorenessButtons: some View {
        ForEach(Soreness.allCases, id: \.self) { option in
            answer(option.title, selected: option == soreness, label: "Soreness \(option.title)") { onSoreness(option) }
        }
    }

    private func answer(_ title: String, selected: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.onAccent : Theme.textSecondary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.xs)
                .background(selected ? Theme.accent : Theme.subtleFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func chips(_ readiness: Readiness) -> some View {
        let healthTitles = Set(readiness.health.map(\.kind.title))
        ForEach(readiness.factors, id: \.title) { factor in
            if healthTitles.contains(factor.title), let onHealth {
                Button(action: onHealth) { chip(factor) }.buttonStyle(.plain)
            } else {
                chip(factor)
            }
        }
    }

    private var breakRow: some View {
        ReadinessBreakRow(spell: spell, onBreak: onBreak, onBack: onBack, canPlan: canPlan)
    }

    private func chip(_ factor: Readiness.Factor) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(factor.title).font(.caption.weight(.semibold))
            Text(factor.detail).font(.caption)
            Text(factor.points > 0 ? "+\(factor.points)" : "\(factor.points)")
                .font(.monoCaption)
                .foregroundStyle(factor.points > 0 ? Theme.success : factor.points < 0 ? Theme.danger : Theme.textSecondary)
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, Theme.Spacing.xs)
        .background(Theme.subtleFill, in: Capsule())
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            emptyMessage
            breakRow
        }
    }

    private var emptyMessage: some View {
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
        ReadinessCard(readiness: app.training.readiness, feeling: .tired)
        ReadinessCard(readiness: Readiness(score: 62, level: .steady, factors: [
            .init(title: "Form", detail: "-6 TSB", points: -7), .init(title: "Feeling", detail: "OK", points: 0),
            .init(title: "Soreness", detail: "Sore", points: -6)
        ], feeling: .okay, soreness: .sore), feeling: .okay, soreness: .sore)
        ReadinessCard(readiness: nil)
        ReadinessCard(readiness: app.training.readiness, onOpenHealth: {})
        ReadinessCard(readiness: app.training.readiness,
                      spell: PlanBreak(reason: .sick, start: Calendar.training.startOfDay(for: .now).addingTimeInterval(-2 * 86_400)))
    }
    .padding()
    .background(Theme.background)
}

#Preview("Readiness with Health") {
    let markers = [HealthMarker(kind: .hrv, value: 48, normalLow: 52, normalHigh: 61, status: .low),
                   HealthMarker(kind: .restingHeartRate, value: 50, normalLow: 47, normalHigh: 53, status: .normal),
                   HealthMarker(kind: .sleep, value: 7.4, normalLow: 6.9, normalHigh: 8.2, status: .normal, deep: 1.2, rem: 1.6)]
    let factors = [Readiness.Factor(title: "Form", detail: "+4 TSB", points: 5), .init(title: "Feeling", detail: "Good", points: 5)]
        + markers.map { Readiness.Factor(title: $0.kind.title, detail: $0.detail, points: $0.isStrain ? -5 : 0) }
    VStack {
        ReadinessCard(readiness: Readiness(score: 80, level: .ready, factors: factors, feeling: .good, health: markers), feeling: .good,
                      onHealth: {})
    }
    .padding()
    .background(Theme.background)
}
