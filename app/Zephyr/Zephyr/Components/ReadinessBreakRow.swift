// Components/ReadinessBreakRow.swift
// Zephyr
//
// The readiness card's way off the bike: "Can't train?" for sick, injured or travelling, and while away, whether the
// rider is better, which eases them back in.

import SwiftUI
import ZephyrKit

struct ReadinessBreakRow: View {
    let spell: PlanBreak?
    var today: Date = .now
    var onBreak: (BreakReason) -> Void = { _ in }
    var onBack: () -> Void = {}
    /// A break replans, so it needs the backend.
    var canPlan = true

    var body: some View {
        if let spell { away(spell) } else { menu }
    }

    private var menu: some View {
        Menu {
            ForEach(BreakReason.allCases) { reason in
                Button { onBreak(reason) } label: { Label(reason.title, systemImage: reason.symbol) }
            }
        } label: {
            Label("Can't train? Sick, injured or away", systemImage: "pause.circle")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        .plannerAction(canPlan)
        .accessibilityLabel("Can't train")
        .accessibilityHint("Pauses your plan while you're sick, injured or travelling")
    }

    private func away(_ spell: PlanBreak) -> some View {
        let days = spell.daysOff(today: today)
        return VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Plan paused: you're \(spell.reason.phrase)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(days == 0 ? "From today. Rest up." : "Day \(days + 1). Readiness leaves these days out of your normal.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            } icon: {
                Image(systemName: spell.reason.symbol).foregroundStyle(Theme.warning)
            }
            Text(days == 0 ? "Changed your mind?" : "Feeling better?")
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
            Button(action: onBack) {
                Text(days == 0 ? "I can train today" : "I'm better, ease me back in").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .plannerAction(canPlan)
            .accessibilityHint(days == 0 ? "Resumes your plan as it was" : "Resumes your plan with a gentler return")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Readiness break row") {
    let today = Calendar.training.startOfDay(for: .now)
    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
        ReadinessBreakRow(spell: nil)
        ReadinessBreakRow(spell: PlanBreak(reason: .sick, start: today.addingTimeInterval(-3 * 86_400)))
        ReadinessBreakRow(spell: PlanBreak(reason: .travelling, start: today))
    }
    .padding()
    .card()
    .padding()
    .background(Theme.background)
}
