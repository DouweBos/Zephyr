// Components/SessionCard.swift
// Zephyr
//
// One planned session: what it is, how long, how hard, its shape, and whether it's done or swapped.

import SwiftUI
import ZephyrKit

struct SessionCard: View {
    let session: PlannedSession
    var style: Style = .full
    var showsDay = false

    enum Style { case full, compact }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    if showsDay {
                        Text(Format.relativeDay(session.date).uppercased())
                            .font(.sectionLabel)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Text(session.title)
                        .font(style == .full ? .cardTitle : .rowTitle)
                        .foregroundStyle(Theme.textPrimary)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                statusBadge
            }
            if style == .full, let template = session.rideTemplate, let variant = session.kind.variant {
                WorkoutProfileView(steps: template.steps(for: variant), height: 44)
            }
            if style == .full, let swap = session.swap {
                Label(swapText(swap), systemImage: "arrow.triangle.swap")
                    .font(.caption)
                    .foregroundStyle(Theme.info)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var icon: some View {
        let color = session.rideTemplate.map { Theme.category($0.category) } ?? Theme.info
        return Image(systemName: session.symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 36, height: 36)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
            .accessibilityHidden(true)
    }

    private var subtitle: String { Self.subtitle(session) }

    /// "42m · 30 TSS · Whole body": length, load, then a ride's variant or a strength session's focus.
    static func subtitle(_ session: PlannedSession) -> String {
        var parts = [Format.minutes(session.durationMinutes), Format.tss(session.plannedTSS)]
        if let variant = session.kind.variant { parts.append(variant.title) }
        if let strength = session.strengthTemplate { parts.append(strength.focus.title) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var statusBadge: some View {
        switch session.status {
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.success)
                .accessibilityLabel("Completed")
        case .missed:
            Text("Missed").font(.caption.weight(.medium)).foregroundStyle(Theme.textSecondary)
        case .skipped:
            Text("Skipped").font(.caption.weight(.medium)).foregroundStyle(Theme.textSecondary)
        case .planned:
            if session.isKey {
                Text("Key")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(Theme.accent)
                    .background(Theme.accentFill, in: Capsule())
            }
        }
    }

    private func swapText(_ swap: SessionSwap) -> String {
        switch swap.kind {
        case .indoor: "Moved indoors: \(swap.reason)"
        case .strength: "Swapped for strength: \(swap.reason)"
        case .move: "Moved from \(Format.relativeDay(swap.originalDate)): \(swap.reason)"
        case .custom: "Your own workout instead of \(SessionSwap.name(of: swap.originalKind))"
        }
    }
}

#Preview("Session card") {
    let sessions = AppSession.preview().training.plan.weeks.flatMap(\.sessions)
    ScrollView {
        VStack(spacing: 12) {
            ForEach(sessions.prefix(5)) { session in
                SessionCard(session: session, showsDay: true).card()
            }
            if let first = sessions.first {
                SessionCard(session: first, style: .compact).card()
            }
        }
        .padding()
    }
    .background(Theme.background)
}
