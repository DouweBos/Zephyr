// Ride/Events/TodayEventsCard.swift
// Zephyr
//
// Today's Zephyr Ride events on Today: the plan's offers first (the session as a group workout, a stand-in), else the
// next starts. The Mac opens one to join; the iPhone shows them read-only, worked out from the same calendar.

import SwiftUI
import ZephyrKit

struct TodayEventsCard: View {
    @Environment(AppSession.self) private var app

    var body: some View {
        if RouteWarmUp.shared.isReady { events }
    }

    @ViewBuilder private var events: some View {
        let offers = app.eventOffers
        let next = offers.isEmpty ? Array(EventSchedule.upcoming(app.eventsToday, at: .now).prefix(2)).map(app.eventFit) : offers
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Label("Zephyr Ride events", systemImage: "flag.checkered").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                ForEach(next, id: \.event.id) { fit in
                    #if os(macOS)
                    NavigationLink { EventDetailView(event: fit.event) } label: { line(fit) }.buttonStyle(.plain)
                    #else
                    line(fit)
                    #endif
                }
                #if os(iOS)
                Text("Join on your Mac in Zephyr Ride.").font(.caption).foregroundStyle(Theme.textSecondary)
                #endif
            }
            .card()
        }
    }

    private func line(_ fit: EventFit) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(EventOfferCard.title(fit)).font(.rowTitle).foregroundStyle(Theme.textPrimary)
            Text(EventOfferCard.label(fit) + " · " + EventRow.details(fit)).font(.caption).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#Preview("Today's events") {
    NavigationStack { TodayEventsCard().padding() }
        .environment(AppSession.preview())
        .frame(width: 600, height: 300)
}
