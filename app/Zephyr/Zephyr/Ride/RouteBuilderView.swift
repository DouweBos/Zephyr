// Ride/RouteBuilderView.swift
// Zephyr
//
// Build or edit a route: the map beside a panel with the route's name, out and back or loop, its distance, climbing
// and profile, Undo, Clear and Remove point, and Build island, which builds it as an imported route would be.

import SwiftUI
import ZephyrKit

struct RouteBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    let model: RouteBuilderModel
    /// Builds the model's track into an island; the sheet closes and the route picker shows its progress.
    let build: (RouteBuilderModel) -> Void
    @State private var query = ""

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 720
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                RouteBuilderMap(model: model)
                    .overlay(alignment: .topLeading) { searchField.frame(maxWidth: 320) }
                    .overlay(alignment: .bottom) { banners }
                panel
                    .frame(width: wide ? 320 : nil)
                    .frame(maxHeight: wide ? .infinity : geo.size.height * 0.45)
            }
        }
        .background(Theme.background)
        .navigationTitle(model.editing == nil ? "Build a route" : "Edit route")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Build island") {
                    build(model)
                    dismiss()
                }
                .disabled(!model.canBuild)
                .accessibilityLabel("Build this route's island")
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
            TextField("Find a town or climb", text: $query)
                .textFieldStyle(.plain)
                .onSubmit { Task { await model.find(query) } }
                .accessibilityLabel("Find a place on the map")
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .glass(in: Capsule())
        .padding(Theme.Spacing.md)
    }

    @ViewBuilder private var banners: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if let message = model.errorMessage {
                GlassToast(symbol: "exclamationmark.triangle", message: message, tone: .negative) { model.dismissError() }
            } else if model.tiles.isOverBudget {
                GlassToast(symbol: "exclamationmark.triangle", message: RouteBuildError.tooManyTiles.errorDescription ?? "", tone: .caution)
            } else if model.tiles.isOffline {
                GlassToast(symbol: "wifi.exclamationmark", message: IslandBuildError.offline.errorDescription ?? "", tone: .caution) {
                    model.tiles.retry()
                }
            } else if let message = model.searchMessage {
                GlassToast(symbol: "magnifyingglass", message: message)
            }
        }
        .padding(Theme.Spacing.xl)
    }

    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                TextField("Route name", text: Binding(get: { model.name }, set: { model.setName($0) }))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Route name")
                Picker("Shape", selection: Binding(get: { model.drawn.shape }, set: { model.setShape($0) })) {
                    Text("Out and back").tag(DrawnRoute.Shape.outAndBack)
                    Text("Loop").tag(DrawnRoute.Shape.loop)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Route shape")
                RouteBuilderStats(model: model)
                HStack {
                    Button { model.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .keyboardShortcut("z", modifiers: .command)
                        .accessibilityLabel("Undo the last point")
                    Button(role: .destructive) { model.clear() } label: { Label("Clear", systemImage: "trash") }
                        .accessibilityLabel("Clear the route")
                }
                .disabled(model.drawn.isEmpty || model.isRouting)
                if let k = model.selected {
                    Button(role: .destructive) { model.remove(k) } label: { Label("Remove point \(k + 1)", systemImage: "minus.circle") }
                        .disabled(model.isRouting)
                        .accessibilityLabel("Remove point \(k + 1) from the route")
                }
                if !model.drawn.isEmpty {
                    Text("Drag a point to move it, click the line to add one, or select a point and press Delete to remove it.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                ImportedRouteAttribution()
            }
            .padding(Theme.Spacing.lg)
        }
        .background(Theme.background)
    }
}

/// The drawn route's lap distance, climbing and profile, or how to start.
struct RouteBuilderStats: View {
    let model: RouteBuilderModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xl) {
                stat("Distance", Format.km(model.lapM))
                stat("Climbing", model.lapGainM.map { "\(Int($0.rounded())) m" } ?? "–")
                if model.isRouting { ProgressView().controlSize(.small).accessibilityLabel("Finding the roads") }
            }
            if let profile = model.profile {
                ElevationProfileView(route: profile, height: 90)
            } else {
                Text(hint)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
            }
            Text(model.drawn.shape == .loop ? "Rides round as a loop." : "Rides out to the last point and back.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private var hint: String {
        if model.drawn.isEmpty { return "Click the map where your route starts, then click each place it goes through." }
        if model.drawn.legs.isEmpty { return "Click where the route goes next." }
        return "Finding the heights"
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Text(value).font(.metric).foregroundStyle(Theme.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Route builder, empty") {
    let app = AppSession.preview()
    NavigationStack {
        RouteBuilderView(model: RouteBuilderModel(store: app.importedRoutes, search: MockPlaceSearch())) { _ in }
    }
    .environment(app)
    .frame(width: 1000, height: 640)
}

#Preview("Route builder stats, empty") {
    let app = AppSession.preview()
    RouteBuilderStats(model: RouteBuilderModel(store: app.importedRoutes, search: MockPlaceSearch()))
        .padding()
        .frame(width: 320)
}
