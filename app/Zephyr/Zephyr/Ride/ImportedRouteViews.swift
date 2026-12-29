// Ride/ImportedRouteViews.swift
// Zephyr
//
// Your routes in Zephyr Ride's route picker: Build a route, Import GPX, the build's progress, a card per imported
// route, and the map and terrain data's attribution.

import SwiftUI
import UniformTypeIdentifiers
import ZephyrKit

extension UTType {
    static let gpx = UTType(filenameExtension: "gpx", conformingTo: .xml) ?? .xml
}

struct ImportedRoutesSection: View {
    @Environment(AppSession.self) private var app
    let style: RouteStyle?
    let columns: [GridItem]
    @State private var picking = false
    @State private var builder: RouteBuilderModel?

    private var store: ImportedRouteStore { app.importedRoutes }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("Your routes").font(.title3.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                Spacer()
                Button { openBuilder() } label: { Label("Build a route", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                    .disabled(store.importing != nil)
                    .accessibilityLabel("Build a route on the map")
                Button { picking = true } label: { Label("Import GPX", systemImage: "square.and.arrow.down") }
                    .disabled(store.importing != nil)
                    .accessibilityLabel("Import a GPX route")
            }
            if let message = store.errorMessage {
                Banner(symbol: "exclamationmark.triangle", message: message, tone: .negative, onDismiss: { store.dismissError() })
            }
            if let importing = store.importing { ImportProgressCard(importing: importing) { store.cancelImport() } }
            if store.isLoading, store.routes.isEmpty {
                ProgressView("Setting up your routes").controlSize(.small).foregroundStyle(Theme.textSecondary)
            } else if store.routes.isEmpty, store.importing == nil {
                Text("Ride any road: draw a route on the map, or import a GPX route from Strava, Komoot, Garmin Connect or your bike computer.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            LazyVGrid(columns: columns, spacing: Theme.Spacing.md) {
                ForEach(store.routes.filter { style == nil || $0.style == style }) { route in
                    NavigationLink { RouteDetailView(route: route) } label: {
                        ImportedRouteCard(route: route, side: store.climb(for: route)?.side ?? "",
                                          isLoop: store.climb(for: route)?.isLoop ?? true, badge: app.routeBadge(for: route.id))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if let plan = store.climb(for: route)?.plan {
                            Button("Edit route", systemImage: "pencil") { openEditor(route, plan: plan) }
                                .disabled(store.importing != nil)
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) { store.delete(route) }
                    }
                }
            }
            if !store.routes.isEmpty || store.importing != nil { ImportedRouteAttribution() }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.gpx]) { result in
            if case .success(let url) = result { Task { await store.importGPX(from: url) } }
        }
        .sheet(item: $builder) { model in
            NavigationStack {
                RouteBuilderView(model: model) { built in
                    Task { await app.buildRoute(built.track, plan: built.plan, replacing: built.editing) }
                }
                .task { await model.reopen(in: CGSize(width: 780, height: 700)) }
            }
            .frame(minWidth: 900, idealWidth: 1100, minHeight: 620, idealHeight: 760)
        }
        .task(id: app.routeBuilderLaunch) { await openFromLaunch() }
    }

    private func openBuilder() { builder = RouteBuilderModel(store: store, search: app.placeSearch) }

    /// Reopens a drawn route's points in the builder; building it replaces the route.
    private func openEditor(_ route: Route, plan: DrawnRoute.Plan) {
        builder = RouteBuilderModel(store: store, search: app.placeSearch, editing: route, plan: plan)
    }

    /// `-ZephyrBuildRoute`: the builder on its points, routed in turn, then built and ridden when asked.
    private func openFromLaunch() async {
        guard let launch = app.routeBuilderLaunch else { return }
        app.routeBuilderLaunch = nil
        let model = RouteBuilderModel(store: store, search: app.placeSearch)
        model.frame(launch.points, in: CGSize(width: 780, height: 700))
        builder = model
        await model.plot(launch.points, shape: launch.shape)
        model.frame(in: CGSize(width: 780, height: 700))
        guard launch.build, model.canBuild else { return }
        builder = nil
        await app.buildRoute(model.track, plan: model.plan, rideWhenBuilt: true)
    }
}

extension RouteBuilderModel: Identifiable {
    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}

/// A route building: the file's name, the step it's on and how far along, with Cancel.
struct ImportProgressCard: View {
    let importing: ImportedRouteStore.Importing
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text(importing.name).font(.headline).foregroundStyle(Theme.textPrimary)
                Spacer()
                Button("Cancel", action: cancel).accessibilityLabel("Cancel importing \(importing.name)")
            }
            ProgressView(value: importing.progress?.fraction ?? 0) {
                Text(importing.progress?.title ?? "Reading the route").font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
    }
}

/// An imported route in the picker, laid out as a classic climb's card.
struct ImportedRouteCard: View {
    @Environment(AppSession.self) private var app
    let route: Route
    let side: String
    let isLoop: Bool
    var badge: RouteBadge?

    private var climbs: [RouteSegment] {
        // An out-and-back meets its climbs once each way up; list each once.
        var seen = Set<String>()
        return route.segments.filter { $0.segment.kind == .climb && seen.insert($0.segment.id).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Label(isLoop ? "Loop \(side)" : "Out and back \(side)",
                      systemImage: isLoop ? "arrow.triangle.2.circlepath" : "arrow.left.arrow.right")
                    .font(.sectionLabel)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                RouteBadgeSeal(badge: badge)
                Text(Format.minutes(Int(app.ridePhysics.estimatedSeconds(for: route, power: app.training.ftp * 0.7) / 60)))
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(route.name).font(.headline).foregroundStyle(Theme.textPrimary)
            ElevationProfileView(route: route, height: 56)
            SurfaceStripView(route: route, height: 4)
            HStack(spacing: Theme.Spacing.lg) {
                Label(Format.km(route.lengthM), systemImage: "arrow.left.and.right")
                Label("\(Int(route.gainM)) m", systemImage: "arrow.up.right")
                Label(climbs.count == 1 ? "1 climb" : "\(climbs.count) climbs", systemImage: "mountain.2")
            }
            .font(.monoCaption)
            .foregroundStyle(Theme.textSecondary)
            ForEach(climbs.prefix(3)) { climb in
                Label("\(Format.km(climb.lengthM)) at \(String(format: "%.1f", climb.segment.averageGrade * 100))%",
                      systemImage: "chart.line.uptrend.xyaxis")
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// Required by OpenMapTiles' and OpenStreetMap's licences, and credited to the terrain tiles' sources.
struct ImportedRouteAttribution: View {
    var body: some View {
        Text(MapTileSource.attribution.joined(separator: ". "))
            .font(.caption2)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview("Your routes") {
    let app = AppSession.preview()
    NavigationStack {
        ScrollView {
            VStack(alignment: .leading) {
                ImportedRoutesSection(style: nil, columns: [GridItem(.adaptive(minimum: 260))])
                if let route = RouteLibrary.route(id: "alpe-dhuez") {
                    ImportedRouteCard(route: route, side: "from Le Bourg-d'Oisans", isLoop: false)
                    ImportedRouteAttribution()
                }
            }
            .padding()
        }
    }
    .environment(app)
    .frame(width: 760, height: 620)
}

#Preview("Your routes, importing") {
    VStack {
        ImportProgressCard(importing: .init(name: "Col du Tourmalet", progress: .init(phase: .terrain, fraction: 0.62))) {}
        ImportProgressCard(importing: .init(name: "Mur de Huy")) {}
    }
    .padding()
    .frame(width: 420)
}

#Preview("Your routes, import failed") {
    Banner(symbol: "exclamationmark.triangle", message: IslandBuildError.offline.errorDescription ?? "", tone: .negative, onDismiss: {})
        .padding()
        .frame(width: 520)
}
