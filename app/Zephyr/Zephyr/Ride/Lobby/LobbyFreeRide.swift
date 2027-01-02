// Ride/Lobby/LobbyFreeRide.swift
// Zephyr
//
// The lobby's free ride tile: roam the island from where the last free ride ended (or Market Square), or pick one of
// Aeolia's routes, a classic climb or your own, as cards or a sortable table.

import SwiftUI
import ZephyrKit

struct LobbyFreeRide: View {
    @Environment(AppSession.self) private var app
    let model: LobbyModel
    @State private var filter = RouteFilter.all
    @State private var showsTable = LaunchOptions.lobbyRouteTable

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: 250), spacing: Theme.Spacing.md)] }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            LobbyRoamCard(lastRoad: app.freeRideMemory.last?.roadName(), model: model)
            HStack(spacing: Theme.Spacing.md) {
                RouteFilterChips(filter: $filter)
                Picker("Show routes as", selection: $showsTable) {
                    Label("Cards", systemImage: "square.grid.2x2").tag(false)
                    Label("Table", systemImage: "list.bullet").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Show routes as cards or a table")
            }
            if showsTable {
                LobbyRouteTable(model: model, filter: filter)
            } else {
                LazyVGrid(columns: columns, spacing: Theme.Spacing.md) {
                    ForEach(EngineRoutes.aeolia.filter { filter.matches($0) && EngineTiles.status.isOffered($0) }) { route in
                        LobbyRouteCard(route: route, selected: model.isSelected(.route(route))) { model.select(.route(route)) }
                    }
                }
                if EngineRoutes.classics.contains(where: { filter.matches($0) && EngineTiles.status.isOffered($0) }) { classicClimbs }
                if filter == .all || app.importedRoutes.routes.contains(where: filter.matches) {
                    ImportedRoutesSection(filter: filter, columns: columns)
                }
            }
        }
    }

    /// The real climbs on their islands in the server's order, each reached through its gate on Summit Isle.
    private var classicClimbs: some View {
        let classics = EngineRoutes.classics.filter { filter.matches($0) && EngineTiles.status.isOffered($0) }
        let listed = app.worldClimbs.climbs.compactMap { climb in classics.first { $0.id == climb.routeID }.map { (climb, $0) } }
        return VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Classic climbs").font(.title3.weight(.semibold)).foregroundStyle(Theme.textPrimary)
            LazyVGrid(columns: columns, spacing: Theme.Spacing.md) {
                ForEach(listed, id: \.0.id) { climb, route in
                    let selected = model.isSelected(.route(route))
                    Button { model.select(.route(route)) } label: {
                        ClassicClimbCard(route: route, climb: climb, badge: app.routeBadge(for: route.id))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                                .strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .contextMenu { NavigationLink("Details") { RouteDetailView(route: route) } }
                }
            }
            Text("Road and land cover © OpenStreetMap contributors (ODbL); elevation from the Copernicus GLO-30 DEM.")
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
        }
        .task { await app.refreshClimbs() }
    }
}

/// Roam the whole island, no route: turn where you like at each junction.
struct LobbyRoamCard: View {
    /// The road the last free ride ended on; nil starts in Market Square.
    let lastRoad: String?
    let model: LobbyModel

    var body: some View {
        let fromSquare = model.isSelected(.roam(fromMarketSquare: true))
        let selected = fromSquare || model.isSelected(.roam(fromMarketSquare: false))
        Button { model.select(.roam(fromMarketSquare: lastRoad == nil)) } label: {
            HStack(spacing: 0) {
                RouteHeroImage(routeID: RouteHeroes.roamID).frame(width: 260, height: 130)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("ROAM AEOLIA").font(.sectionLabel).foregroundStyle(Theme.accent)
                    Text(lastRoad.map { "Carry on from \($0)" } ?? "From Market Square").font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(lastRoad == nil ? "Pick your turn at each junction with the arrow keys."
                         : "Where your last free ride ended: pick your turn at each junction.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if lastRoad != nil {
                        Picker("Start", selection: Binding(get: { fromSquare }, set: { model.select(.roam(fromMarketSquare: $0)) })) {
                            Text("Carry on").tag(false)
                            Text("Market Square").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 260)
                        .accessibilityLabel("Where the free ride starts")
                    }
                }
                .padding(Theme.Spacing.lg)
                Spacer(minLength: 0)
            }
            .lobbySelectable(selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(lastRoad.map { "Roam Aeolia from \($0), where your last free ride ended" } ?? "Roam Aeolia from Market Square")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#Preview("Lobby free ride") {
    let app = AppSession.preview()
    let model = LobbyModel(app: app)
    model.pick(.freeRide)
    return NavigationStack {
        ScrollView { LobbyFreeRide(model: model).padding() }
    }
    .environment(app)
    .frame(width: 900, height: 800)
    .background(Theme.background)
}
