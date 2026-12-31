// Ride/Lobby/LobbyHeader.swift
// Zephyr
//
// The top of the lobby: the live count from the server's lobby and the three ways to start as large tiles.

import SwiftUI
import ZephyrKit

/// "148 riding on Aeolia" with a live dot; a placeholder while the lobby resolves, never 0.
struct LobbyLiveLine: View {
    let state: WorldLobbyStore.State
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            switch state {
            case .loading:
                Circle().fill(Theme.textSecondary).frame(width: 8, height: 8)
                Text("148 riding on Aeolia").font(.subheadline.weight(.semibold)).redacted(reason: .placeholder)
                    .accessibilityLabel("Finding who's riding")
            case .offline:
                Image(systemName: "icloud.slash").foregroundStyle(Theme.textSecondary)
                Text("Riders show once Zephyr can reach its server").font(.subheadline).foregroundStyle(Theme.textSecondary)
            case .loaded(let lobby):
                // A symbol effect pulses in Core Animation, so the lobby isn't laid out again every frame.
                Image(systemName: "circle.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(Theme.success)
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                    .accessibilityHidden(true)
                Text("\(lobby.riding) riding on Aeolia")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.textPrimary)
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, 6)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 0.5))
    }
}

/// The three ways to start, one picked.
struct LobbyModeTiles: View {
    @Environment(AppSession.self) private var app
    let model: LobbyModel

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            ForEach(LobbyMode.allCases) { mode in
                let picked = model.mode == mode
                Button { withAnimation(.snappy(duration: 0.2)) { model.pick(mode) } } label: {
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: mode.symbol)
                            .font(.title2)
                            .foregroundStyle(picked ? Theme.onAccent : Theme.accent)
                            .frame(width: 48, height: 48)
                            .background(picked ? Theme.accent : Theme.accentFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.title).font(.cardTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                            Text(detail(mode)).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(Theme.Spacing.md)
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .lobbySelectable(picked)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
                .accessibilityValue(detail(mode))
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
    }

    private func detail(_ mode: LobbyMode) -> String {
        switch mode {
        case .pacer:
            let pacers = app.pacers()
            guard let lobby = app.worldLobby.lobby else { return "\(pacers.count) pacers, each on their own route" }
            let riding = pacers.reduce(0) { $0 + lobby.groupSize(pacerID: $1.id, name: $1.name) }
            return "\(pacers.count) pacers · \(riding) in their groups"
        case .freeRide:
            return "\(EngineRoutes.aeolia.count) routes, or roam the island"
        case .workout:
            if let name = (app.zephyrRideWorkout?.template ?? app.todaysRideToStart?.template)?.name { return "Today: \(name)" }
            return "Any workout, on its best route"
        }
    }
}

#Preview("Lobby header") {
    let app = AppSession.preview()
    app.worldLobby.show(.loaded(.preview))
    return VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
        HStack { LobbyLiveLine(state: .loading); LobbyLiveLine(state: .offline); LobbyLiveLine(state: .loaded(.preview)) }
        LobbyModeTiles(model: LobbyModel(app: app))
    }
    .environment(app)
    .padding()
    .frame(width: 960)
    .background(Theme.background)
}
