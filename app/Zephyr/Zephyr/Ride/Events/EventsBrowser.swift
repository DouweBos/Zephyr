// Ride/Events/EventsBrowser.swift
// Zephyr
//
// The lobby's All events: the plan's offers first, then what starts in the next 60 minutes, later today and tomorrow,
// filtered by type (whatever the calendar has) and by level.

import SwiftUI
import ZephyrKit

struct EventsBrowser: View {
    @Environment(AppSession.self) private var app
    @State private var browse = EventBrowse()
    /// Refreshed every half minute so countdowns and the next-hour section move on.
    @State private var now = Date.now

    private var tomorrow: EventCalendar.Day {
        app.eventDay(on: Calendar.training.date(byAdding: .day, value: 1, to: app.training.now()) ?? now)
    }

    var body: some View {
        let today = app.eventDay
        let split = browse.split(today.events, at: now)
        let next = browse.split(tomorrow.events, at: now)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Events").font(.system(.largeTitle, design: .rounded, weight: .bold)).foregroundStyle(Theme.textPrimary)
                    Text(subtitle(today)).font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
                filters(types: EventBrowse.types(in: today.events + tomorrow.events))
                if !app.eventOffers.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text("For your plan").font(.title3.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                        ForEach(app.eventOffers, id: \.event.id) { fit in
                            NavigationLink { EventDetailView(event: fit.event) } label: { EventOfferCard(fit: fit, now: now) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                section("Starting in the next 60 minutes", events: split.soon, day: today,
                        empty: app.hasEventCalendar ? "Nothing of these starts in the next hour." : Self.offline)
                section("Later today", events: split.later, day: today, empty: "That's all for today: the calendar starts again at 06:00.")
                if !tomorrow.events.isEmpty {
                    section("Tomorrow", events: next.soon + next.later, day: tomorrow, empty: "Nothing of these tomorrow.")
                }
            }
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Events")
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                now = .now
            }
        }
    }

    static let offline = "The calendar comes from Zephyr's server: it shows once Zephyr can reach it."

    private func subtitle(_ day: EventCalendar.Day) -> String {
        let base = "Group rides, workouts and races, every half hour"
        return day.category.map { "\(base) · you race in \($0.rawValue)" } ?? base
    }

    private func filters(types: [EventType]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.sm) {
                    chip("All types", symbol: nil, picked: browse.type == nil) { browse.type = nil }
                    ForEach(types) { type in
                        chip(type.title, symbol: type.symbol, picked: browse.type == type) { browse.type = browse.type == type ? nil : type }
                    }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.sm) {
                    chip("Any level", symbol: nil, picked: browse.level == nil) { browse.level = nil }
                    ForEach(EventLevel.allCases) { level in
                        chip(level.title, symbol: nil, picked: browse.level == level) { browse.level = browse.level == level ? nil : level }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, symbol: String?, picked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let symbol { Label(title, systemImage: symbol) } else { Text(title) }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, 6)
            .foregroundStyle(picked ? Theme.onAccent : Theme.textPrimary)
            .background(picked ? Theme.accent : Theme.subtleFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private func section(_ title: String, events: [RideEvent], day: EventCalendar.Day, empty: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(Theme.textPrimary).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(events) { event in
                    NavigationLink { EventDetailView(event: event) } label: {
                        EventRow(fit: day.fit(event), now: now, signedUp: day.isSignedUp(event))
                    }
                    .buttonStyle(.plain)
                    if event.id != events.last?.id { Divider() }
                }
                if events.isEmpty {
                    Text(empty).font(.subheadline).foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Spacing.md)
                }
            }
            .panel()
        }
    }
}

#Preview("Events browser") {
    NavigationStack { EventsBrowser() }
        .environment(AppSession.preview())
        .frame(width: 1_000, height: 860)
}
