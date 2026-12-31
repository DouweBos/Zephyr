// Ride/Lobby/LobbyPacers.swift
// Zephyr
//
// The lobby's pacer tile: a card per pacer of the ladder with their kit's colour, W/kg, zone for you, route and how
// many ride in their group right now, from the server's lobby.

import SwiftUI
import ZephyrKit

struct LobbyPacers: View {
    @Environment(AppSession.self) private var app
    let model: LobbyModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Each pacer rides their own route all day at one W/kg, a group on their wheel. You start at the back of their "
                 + "group where they are right now; holding on is up to you.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.md), count: 3), spacing: Theme.Spacing.md) {
                ForEach(app.pacers()) { pacer in
                    LobbyPacerCard(pacer: pacer, group: groupSize(pacer), selected: model.isSelected(.pacer(pacer))) {
                        model.select(.pacer(pacer))
                    }
                }
            }
        }
    }

    /// Nil while the lobby resolves, or without the server.
    private func groupSize(_ pacer: Pacer) -> Int? {
        app.worldLobby.lobby?.groupSize(pacerID: pacer.id, name: pacer.name)
    }
}

struct LobbyPacerCard: View {
    let pacer: Pacer
    /// Riders in their group now; nil until the lobby answers.
    let group: Int?
    let selected: Bool
    let select: () -> Void

    private var routeName: String { EngineRoutes.route(id: pacer.routeID)?.name ?? pacer.routeID }
    private var kit: Color { Theme.World.kit(RiderLook.pacerPaints[max(0, min(pacer.look, RiderLook.pacerPaints.count - 1))]) }

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 0) {
                RouteHeroImage(routeID: pacer.routeID, route: EngineRoutes.route(id: pacer.routeID))
                    .frame(height: 96)
                    .overlay(alignment: .bottom) { kit.frame(height: 5) }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                        Text(pacer.name).font(.cardTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        Text(pacer.country).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                        Spacer(minLength: 0)
                        Circle().fill(kit).frame(width: 14, height: 14).overlay(Circle().strokeBorder(Theme.border))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(String(format: "%.1f", pacer.wattsPerKg)).font(.metricLarge).foregroundStyle(Theme.textPrimary)
                        Text("W/kg").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    }
                    Text(pacer.suggested ? "\(pacer.zone) for you · fits this session" : "\(pacer.zone) for you")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(pacer.suggested ? Theme.onAccent : Theme.accent)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, 3)
                        .background(pacer.suggested ? Theme.accent : Theme.accentFill, in: Capsule())
                    Divider()
                    Label(routeName, systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    groupLine
                }
                .padding(Theme.Spacing.md)
            }
            .lobbySelectable(selected)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pacer.name), \(pacer.country), \(String(format: "%.1f", pacer.wattsPerKg)) watts per kilo on \(routeName)")
        .accessibilityValue("\(pacer.zone) for you\(group.map { ", \($0) in the group" } ?? "")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var groupLine: some View {
        if let group {
            Label("\(group) in the group", systemImage: "person.2.fill")
                .font(.monoCaption)
                .foregroundStyle(Theme.textPrimary)
                .contentTransition(.numericText())
        } else {
            Label("00 in the group", systemImage: "person.2.fill").font(.monoCaption).redacted(reason: .placeholder)
        }
    }
}

#Preview("Lobby pacers") {
    HStack(spacing: Theme.Spacing.md) {
        LobbyPacerCard(pacer: Pacer.preview[1], group: 12, selected: true) {}
        LobbyPacerCard(pacer: Pacer(id: 902, name: "Marit Dahl", country: "NO", wattsPerKg: 2.8, routeID: "windmill-run", look: 2,
                                    zone: "Tempo", suggested: true), group: 9, selected: false) {}
        LobbyPacerCard(pacer: Pacer.preview[4], group: nil, selected: false) {}
    }
    .frame(width: 720)
    .padding()
    .background(Theme.background)
}
