// Ride/Lobby/LobbyView.swift
// Zephyr
//
// Zephyr Ride's lobby, as an online game's: who's riding and the three ways to start, the picked one's cards, a rail
// with the riders on Aeolia, the next events and the Garage, and one Ride button floating at the bottom.

import SwiftUI
import ZephyrKit

struct LobbyView: View {
    @Environment(AppSession.self) private var app
    @State private var model: LobbyModel?
    @State private var showsWorkout = false
    /// `-ZephyrLobby events` opens on All events.
    @State private var showsEvents = LaunchOptions.lobbyMode == "events"
    @State private var showsGarage = LaunchOptions.garage
    @State private var width: CGFloat = 1_200

    /// Wide enough for the rail beside the content.
    private var railBeside: Bool { width >= 1_000 }

    var body: some View {
        ScrollView {
            if let model {
                content(model)
                    .padding(Theme.Spacing.xl)
                    .padding(.bottom, 96)
            }
        }
        .background(Theme.background)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .overlay(alignment: .bottom) {
            if let model { LobbyRideBar(model: model).frame(maxWidth: 980) }
        }
        // A GPX file dropped from Finder imports as Import GPX would.
        .dropDestination(for: URL.self) { urls, _ in
            guard let gpx = urls.first(where: { $0.pathExtension.lowercased() == "gpx" }) else { return false }
            Task { await app.importedRoutes.importGPX(from: gpx) }
            return true
        }
        .navigationTitle("Zephyr Ride")
        // A workout sent from Today, its session or its library page goes straight to its matched route.
        .navigationDestination(isPresented: $showsWorkout) {
            if let pending = app.zephyrRideWorkout {
                RouteDetailView(workout: pending.template, session: pending.session)
            }
        }
        .navigationDestination(isPresented: $showsEvents) { EventsBrowser() }
        .navigationDestination(isPresented: $showsGarage) { GarageView() }
        .onAppear {
            if model == nil { model = LobbyModel(app: app) }
            showsWorkout = app.takeZephyrRideWorkoutToOpen()
        }
        .onChange(of: app.opensZephyrRideWorkout) { _, opens in
            if opens { showsWorkout = app.takeZephyrRideWorkoutToOpen() }
        }
        .task { await app.followWorldLobby() }
    }

    @ViewBuilder private func content(_ model: LobbyModel) -> some View {
        if railBeside {
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                main(model).frame(maxWidth: .infinity, alignment: .leading)
                LobbyRail().frame(width: 320)
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                main(model)
                LobbyRail()
            }
        }
    }

    private func main(_ model: LobbyModel) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            HStack(alignment: .firstTextBaseline) {
                Text("Aeolia").font(.system(.largeTitle, design: .rounded, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Spacer()
                LobbyLiveLine(state: app.worldLobby.state)
            }
            LobbyChallenges()
            LobbyModeTiles(model: model)
            switch model.mode {
            case .pacer: LobbyPacers(model: model)
            case .freeRide: LobbyFreeRide(model: model)
            case .workout: LobbyWorkouts(model: model)
            }
        }
    }
}

#Preview("Zephyr Ride lobby") {
    let app = AppSession.preview()
    app.worldLobby.show(.loaded(.preview))
    app.worldChallenges.show(.loaded(.preview))
    return NavigationStack { LobbyView() }
        .environment(app)
        .frame(width: 1_280, height: 860)
}

#Preview("Zephyr Ride lobby, loading") {
    NavigationStack { LobbyView() }
        .environment(AppSession.preview())
        .frame(width: 900, height: 760)
}
