// Ride/Events/EventRows.swift
// Zephyr
//
// The events browser's rows: the plan's offer as a card (the session as a group workout, an event that can stand in
// for it) and one line per event with its load, how it sits with the plan and its status.

import SwiftUI
import ZephyrKit

/// "Ride today's VO2 Max with 32 others at 18:30": the plan's offer, on top.
struct EventOfferCard: View {
    let fit: EventFit
    let now: Date

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: fit.event.kind.symbol).font(.title2).foregroundStyle(Theme.accent).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.label(fit)).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Text(Self.title(fit)).font(.headline).foregroundStyle(Theme.textPrimary)
                Text(EventRow.status(fit.event, now: now)).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    static func label(_ fit: EventFit) -> String {
        switch fit.verdict {
        case .ridesSession: "Today's session, together"
        case .standsIn(let session): "Stands in for \(SessionReview.name(of: session))"
        case .offPlan: fit.event.kind.title
        }
    }

    static func title(_ fit: EventFit) -> String {
        let time = fit.event.start.formatted(date: .omitted, time: .shortened)
        switch fit.verdict {
        case .ridesSession: return "Ride \(fit.event.name) with \(fit.event.fieldSize) others at \(time)"
        case .standsIn, .offPlan: return "\(fit.event.name) at \(time), \(fit.event.fieldSize) riders"
        }
    }
}

/// One line of the calendar: when, what, where, how hard, and how it sits with today's plan.
struct EventRow: View {
    let fit: EventFit
    let now: Date
    var signedUp = false

    var body: some View {
        let event = fit.event
        HStack(spacing: Theme.Spacing.md) {
            Text(event.start.formatted(date: .omitted, time: .shortened)).font(.monoCaption).foregroundStyle(Theme.textPrimary)
                .frame(width: 56, alignment: .leading)
            Image(systemName: event.kind.symbol).foregroundStyle(Theme.accent).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                Text(Self.details(fit)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if signedUp {
                    Label("Signed up", systemImage: "checkmark.circle.fill").font(.caption2.weight(.semibold)).foregroundStyle(Theme.accent)
                } else if let badge = Self.badge(fit) {
                    Text(badge.text).font(.caption2.weight(.semibold)).foregroundStyle(badge.warns ? Theme.warning : Theme.success)
                }
                Text(Self.status(event, now: now)).font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    static func details(_ fit: EventFit) -> String {
        let event = fit.event
        var parts = [event.kind.title, event.routeName, event.course]
        if let leader = event.leaderWattsPerKg { parts.append(String(format: "%.1f W/kg", leader)) }
        if let load = fit.load { parts.append("\(load.minutes) min · \(Int(load.tss.rounded())) TSS") }
        return parts.joined(separator: " · ")
    }

    static func badge(_ fit: EventFit) -> (text: String, warns: Bool)? {
        switch fit.verdict {
        case .ridesSession: ("Your session", false)
        case .standsIn: ("Stands in", false)
        case .offPlan:
            fit.warnings.contains { $0.kind == .hardOnEasyDay } ? ("Hard on an easy day", true) : nil
        }
    }

    static func status(_ event: RideEvent, now: Date) -> String {
        switch event.availability(at: now) {
        case .upcoming(let seconds): "Pen opens in \(Format.minutes(Int(seconds / 60) + 1))"
        case .pen(let seconds): "Pen open, starts in \(Format.minutes(Int(seconds / 60) + 1))"
        case .lateJoin: "Under way, join late"
        case .closed: "Under way"
        }
    }
}
