// Ride/Lobby/LobbyRail.swift
// Zephyr
//
// The lobby's rail: who's on Aeolia now, the next events with their countdowns and Sign up, and the Garage.

import SwiftUI
import ZephyrKit

struct LobbyRail: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            WhosRidingCard()
            NextEventsCard()
            LobbyGarageCard()
        }
    }
}

/// A few riders who just rode out, each in their kit's colour with their country, and how many more.
struct WhosRidingCard: View {
    @Environment(AppSession.self) private var app
    static let shown = 6

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("On Aeolia now").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            switch app.worldLobby.state {
            case .loading:
                ForEach(0..<4, id: \.self) { _ in row(name: "Rider name", country: "NL", route: "Polder Ring", kit: Theme.subtleFill) }
                    .redacted(reason: .placeholder)
            case .offline:
                Text("Riders show once Zephyr can reach its server.").font(.subheadline).foregroundStyle(Theme.textSecondary)
            case .loaded(let lobby):
                ForEach(lobby.latest(Self.shown)) { rider in
                    row(name: rider.name, country: rider.country,
                        route: EngineRoutes.route(id: rider.routeID)?.name ?? rider.routeID,
                        kit: Theme.World.kit(RiderLook.worldKit(rider.kit).jersey))
                }
                if lobby.riding > Self.shown {
                    Text("and \(lobby.riding - min(Self.shown, lobby.latest(Self.shown).count)) more")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func row(name: String, country: String, route: String, kit: Color) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Circle().fill(kit).frame(width: 12, height: 12).overlay(Circle().strokeBorder(Theme.border)).accessibilityHidden(true)
            Text(name).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
            Text(country).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            Spacer(minLength: Theme.Spacing.sm)
            Text(route).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The next three starts of the server's calendar, the plan's offer first, with countdowns and Sign up.
struct NextEventsCard: View {
    @Environment(AppSession.self) private var app
    @State private var now = Date.now
    @State private var signing: Set<String> = []

    private var events: [RideEvent] {
        let offers = app.eventOffers.map(\.event)
        let rest = app.eventDay.upcoming(at: now).filter { event in !offers.contains { $0.id == event.id } }
        return Array((offers + rest).prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("Next events").font(.cardTitle).foregroundStyle(Theme.textPrimary)
                Spacer()
                NavigationLink("All events") { ScrollView { EventCalendarSection().padding(Theme.Spacing.lg) }.background(Theme.background) }
                    .buttonStyle(.borderless)
            }
            if events.isEmpty {
                Text(app.hasEventCalendar ? "That's all for today: the calendar starts again at 06:00."
                     : "The calendar shows once Zephyr can reach its server.")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            ForEach(events) { event in
                NavigationLink { EventDetailView(event: event) } label: { row(event) }.buttonStyle(.plain)
                if event.id != events.last?.id { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                now = .now
            }
        }
    }

    private func row(_ event: RideEvent) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: event.kind.symbol).foregroundStyle(Theme.accent).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.name).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Text("\(event.start.formatted(date: .omitted, time: .shortened)) · \(event.routeName)")
                    .font(.monoCaption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                Text(Self.countdown(event, now: now)).font(.monoCaption).foregroundStyle(Theme.accent)
            }
            Spacer(minLength: Theme.Spacing.xs)
            signUp(event)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private func signUp(_ event: RideEvent) -> some View {
        if app.eventDay.isSignedUp(event) {
            Label("Signed up", systemImage: "checkmark.circle.fill").labelStyle(.iconOnly).font(.title3).foregroundStyle(Theme.accent)
                .accessibilityLabel("Signed up for \(event.name)")
        } else if signing.contains(event.id) {
            ProgressView().controlSize(.small).accessibilityLabel("Signing up for \(event.name)")
        } else {
            Button("Sign up") { signUp(for: event) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(event.availability(at: now) == .closed)
                .accessibilityLabel("Sign up for \(event.name)")
        }
    }

    private func signUp(for event: RideEvent) {
        guard app.isSignedIn else { return app.showsSignIn = true }
        signing.insert(event.id)
        Task {
            _ = await app.training.signUp(for: event)
            signing.remove(event.id)
        }
    }

    static func countdown(_ event: RideEvent, now: Date) -> String {
        switch event.availability(at: now) {
        case .upcoming(let seconds): "Pen opens in \(Format.minutes(Int(seconds / 60) + 1))"
        case .pen(let seconds): "Starts in \(Format.minutes(Int(seconds / 60) + 1))"
        case .lateJoin: "Under way, join late"
        case .closed: "Under way"
        }
    }
}

/// Your rider, kit and bike, as Zephyr Ride draws them.
struct LobbyGarageCard: View {
    var body: some View {
        NavigationLink { GarageView() } label: {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "bicycle").font(.title2).foregroundStyle(Theme.accent).frame(width: 36).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Garage").font(.cardTitle).foregroundStyle(Theme.textPrimary)
                    Text("Your rider, kit and bike: looks only, never your speed.").font(.caption).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Garage: your rider, kit and bike")
    }
}

#Preview("Next events") {
    let app = AppSession.preview()
    app.worldLobby.show(.loaded(.preview))
    return NavigationStack { ScrollView { LobbyRail().padding() }.frame(width: 340) }
        .environment(app)
        .frame(height: 760)
        .background(Theme.background)
}
