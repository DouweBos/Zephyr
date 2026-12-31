// Ride/Lobby/LobbyRideBar.swift
// Zephyr
//
// The lobby's one Ride button, in glass floating over the bottom of the lobby: what's selected, a line about it, and Ride.

import SwiftUI
import ZephyrKit

struct LobbyRideBar: View {
    @Environment(AppSession.self) private var app
    let model: LobbyModel

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            thumbnail
                .frame(width: 88, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.cardTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: Theme.Spacing.md)
            if case .workout(let template, let session) = model.selection {
                NavigationLink { RouteDetailView(workout: template, session: session) } label: {
                    Label("Choose route", systemImage: "map")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            Button { model.ride(in: app) } label: {
                Label("Ride", systemImage: "play.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(minWidth: 140, minHeight: 50)
                    .background(Theme.accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .disabled(model.selection == nil)
            .accessibilityLabel("Ride: \(title)")
        }
        .padding(Theme.Spacing.md)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.bottom, Theme.Spacing.md)
    }

    @ViewBuilder private var thumbnail: some View {
        switch model.selection {
        case .route(let route): RouteHeroImage(routeID: route.id, route: route)
        case .roam, nil: RouteHeroImage(routeID: RouteHeroes.roamID)
        case .pacer(let pacer):
            RouteHeroImage(routeID: pacer.routeID).overlay(alignment: .bottom) {
                Theme.World.kit(RiderLook.pacerPaints[max(0, min(pacer.look, RiderLook.pacerPaints.count - 1))]).frame(height: 4)
            }
        case .workout(let template, _):
            ZStack {
                Theme.category(template.category)
                Image(systemName: template.category.symbol).font(.title2).foregroundStyle(Theme.onAccent)
            }
        }
    }

    private var title: String {
        switch model.selection {
        case .pacer(let pacer): "Ride with \(pacer.name)"
        case .route(let route): route.name
        case .roam(let fromMarketSquare):
            fromMarketSquare ? "Roam Aeolia from Market Square"
                : app.freeRideMemory.last?.roadName().map { "Roam Aeolia from \($0)" } ?? "Roam Aeolia from Market Square"
        case .workout(let template, _): template.name
        case nil: "Pick a ride"
        }
    }

    private var detail: String {
        switch model.selection {
        case .pacer(let pacer):
            let route = EngineRoutes.route(id: pacer.routeID)?.name ?? pacer.routeID
            return "\(String(format: "%.1f", pacer.wattsPerKg)) W/kg on \(route) · \(pacer.zone) for you"
        case .route(let route):
            let minutes = Int(app.ridePhysics.estimatedSeconds(for: route, power: app.training.ftp * 0.7) / 60)
            return "\(Format.km(route.lengthM)) · \(Int(route.gainM)) m climbing · about \(Format.minutes(minutes))"
        case .roam: return "No route: pick your turn at each junction"
        case .workout(let template, _): return "\(Format.indoorLength(template)) · \(LobbyWorkouts.matchLine(template))"
        case nil: return "A pacer, a route or a workout"
        }
    }
}
