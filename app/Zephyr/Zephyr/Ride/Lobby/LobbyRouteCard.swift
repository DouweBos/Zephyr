// Ride/Lobby/LobbyRouteCard.swift
// Zephyr
//
// A route in the lobby: its hero still with the style and estimated time over it, then its name, profile, surface
// and figures. Clicking selects it for Ride; Details opens its route page.

import SwiftUI
import ZephyrKit

struct LobbyRouteCard: View {
    @Environment(AppSession.self) private var app
    let route: Route
    let selected: Bool
    let select: () -> Void

    private var minutes: Int { Int(app.ridePhysics.estimatedSeconds(for: route, power: app.training.ftp * 0.7) / 60) }

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 0) {
                RouteHeroImage(routeID: route.id, route: route)
                    .frame(height: 140)
                    .overlay(alignment: .topLeading) {
                        LobbyChip(text: route.style.title, symbol: route.style.symbol).padding(Theme.Spacing.sm)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        LobbyChip(text: Format.minutes(minutes), symbol: "clock").padding(Theme.Spacing.sm)
                    }
                    .overlay(alignment: .bottomLeading) {
                        if let badge = app.routeBadge(for: route.id), badge.isEarned {
                            LobbyChip(text: badge.completions.count > 1 ? "Ridden ×\(badge.completions.count)" : "Badge earned",
                                      symbol: "checkmark.seal.fill")
                                .padding(Theme.Spacing.sm)
                        }
                    }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    HStack {
                        Text(route.name).font(.cardTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        Spacer(minLength: Theme.Spacing.xl)
                    }
                    ElevationProfileView(route: route, height: 36, showsClimbs: false)
                    SurfaceStripView(route: route, height: 3)
                    HStack(spacing: Theme.Spacing.md) {
                        // Length and gain never truncate; the third figure shortens or goes first.
                        Label(Format.km(route.lengthM), systemImage: "arrow.left.and.right").fixedSize()
                        Label("\(Int(route.gainM)) m", systemImage: "arrow.up.right").fixedSize()
                        Spacer(minLength: 0)
                        if let roughest = route.surfaceShares.first, roughest.metres >= 1000 {
                            ViewThatFits {
                                Label("\(roughest.surface.title) \(Format.km(roughest.metres))", systemImage: roughest.surface.symbol)
                                Label(roughest.surface.title, systemImage: roughest.surface.symbol)
                                Image(systemName: roughest.surface.symbol).accessibilityLabel(roughest.surface.title)
                                Color.clear.frame(width: 0)
                            }
                        } else if !route.climbs.isEmpty {
                            ViewThatFits {
                                Label(route.climbs.count == 1 ? "1 climb" : "\(route.climbs.count) climbs", systemImage: "mountain.2")
                                Color.clear.frame(width: 0)
                            }
                        }
                    }
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Theme.Spacing.md)
            }
            .lobbySelectable(selected)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            NavigationLink { RouteDetailView(route: route) } label: {
                Image(systemName: "info.circle.fill")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Theme.textPrimary, Theme.surface)
            }
            .buttonStyle(.plain)
            .padding(Theme.Spacing.sm)
            .accessibilityLabel("\(route.name) details")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(route.name), \(route.style.title), \(Format.km(route.lengthM)), \(Int(route.gainM)) metres climbing, "
            + "about \(Format.minutes(minutes))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small label over a hero still, on the surface colour so it reads over any sky.
struct LobbyChip: View {
    let text: String
    var symbol: String?

    var body: some View {
        Group {
            if let symbol { Label(text, systemImage: symbol) } else { Text(text) }
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 3)
        .background(Theme.surface.opacity(0.9), in: Capsule())
    }
}

extension View {
    /// A lobby card: a panel with the accent's outline while selected.
    func lobbySelectable(_ selected: Bool) -> some View {
        panel()
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2.5)
            )
            .shadow(color: selected ? Theme.accent.opacity(0.25) : .clear, radius: 10, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .pointerHover()
            .animation(.easeOut(duration: 0.15), value: selected)
    }
}

#Preview("Lobby route cards") {
    NavigationStack {
        HStack(spacing: Theme.Spacing.md) {
            ForEach(Array(EngineRoutes.aeolia.prefix(3).enumerated()), id: \.element.id) { k, route in
                LobbyRouteCard(route: route, selected: k == 0) {}.frame(width: 280)
            }
        }
        .padding()
    }
    .environment(AppSession.preview())
    .background(Theme.background)
}
