// Ride/ZephyrRideView.swift
// Zephyr
//
// Zephyr Ride's home: ride free round the island, the classic climbs, your imported routes, every route by style,
// and a workout to match to one. Riding takes over the window.

import SwiftUI
import ZephyrKit

struct ZephyrRideView: View {
    @Environment(AppSession.self) private var app

    var body: some View {
        if let ride = app.zephyrRide {
            RideScreen(ride: ride)
        } else if let starting = app.zephyrRideStarting {
            LoadingWorldCard(load: .starting, title: starting.title, startsWhenReady: starting.armed, start: app.armZephyrRideStart,
                             close: app.cancelZephyrRideStart)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.World.cover)
        } else {
            NavigationStack { RoutePickerView() }
        }
    }
}

struct RoutePickerView: View {
    @Environment(AppSession.self) private var app
    @State private var filter = RouteFilter.all
    @State private var showsWorkout = false

    private var todaysRide: PlannedSession? {
        app.isSignedIn ? app.training.todaysSessions.first { $0.kind.isRide && $0.status == .planned } : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                workoutCard
                EventCalendarSection()
                freeRideCard
                PacePartnerPicker(partners: app.pacePartners(for: nil), selected: app.zephyrRidePartner, isWorkout: false) {
                    app.choosePacePartner($0)
                }
                garageCard
                RouteFilterChips(filter: $filter)
                if EngineRoutes.classics.contains(where: filter.matches) { classicClimbs }
                if filter == .all || app.importedRoutes.routes.contains(where: filter.matches) {
                    ImportedRoutesSection(filter: filter, columns: columns)
                }
                LazyVGrid(columns: columns, spacing: Theme.Spacing.md) {
                    ForEach(EngineRoutes.aeolia.filter(filter.matches)) { route in
                        NavigationLink { RouteDetailView(route: route) } label: { RouteCard(route: route) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(Theme.Spacing.lg)
        }
        .background(Theme.background)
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
        .onAppear { showsWorkout = app.takeZephyrRideWorkoutToOpen() }
        .onChange(of: app.opensZephyrRideWorkout) { _, opens in
            if opens { showsWorkout = app.takeZephyrRideWorkoutToOpen() }
        }
    }

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: 260), spacing: Theme.Spacing.md)] }

    /// The real climbs on their islands, each a ride over its bridge, up and back.
    private var classicClimbs: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Classic climbs").font(.title3.weight(.semibold)).foregroundStyle(Theme.textPrimary)
            LazyVGrid(columns: columns, spacing: Theme.Spacing.md) {
                ForEach(EngineRoutes.classics.filter(filter.matches)) { route in
                    if let island = ClimbRoutes.island(for: route) {
                        NavigationLink { RouteDetailView(route: route) } label: {
                            ClassicClimbCard(route: route, island: island, badge: app.routeBadge(for: route.id))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Text("Road and land cover © OpenStreetMap contributors (ODbL); elevation from the Copernicus GLO-30 DEM.")
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    /// The whole island, no route: turn where you like at each junction.
    private var freeRideCard: some View {
        FreeRideCard(lastRoad: app.freeRideMemory.last?.roadName()) { fromMarketSquare in
            app.startZephyrRide(route: AppSession.freeRideStart.route, fromMarketSquare: fromMarketSquare)
        }
    }

    /// Your rider, kit and bike, as Zephyr Ride draws them.
    private var garageCard: some View {
        NavigationLink { GarageView() } label: {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "bicycle").font(.title2).foregroundStyle(Theme.accent).frame(width: 36).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Garage").font(.headline).foregroundStyle(Theme.textPrimary)
                    Text("Your rider, kit and bike: looks only, never your speed.").font(.caption).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Garage: your rider, kit and bike")
    }

    /// A workout waiting from its detail page, or today's planned ride, matched to a route.
    @ViewBuilder private var workoutCard: some View {
        let pending = app.zephyrRideWorkout?.template ?? todaysRide.flatMap { WorkoutLibrary.template(id: $0.kind.templateID) }
        if let template = pending {
            NavigationLink {
                RouteDetailView(workout: template, session: app.zephyrRideWorkout?.session ?? todaysRide)
            } label: {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: template.category.symbol)
                        .font(.title2)
                        .foregroundStyle(Theme.category(template.category))
                        .frame(width: 36)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.zephyrRideWorkout == nil ? "Today's ride" : "Ride a workout")
                            .font(.sectionLabel)
                            .foregroundStyle(Theme.textSecondary)
                        Text(template.name).font(.headline).foregroundStyle(Theme.textPrimary)
                        Text(RouteWorkout.wantsClimbs(template)
                            ? "Matched to a route so the hard parts land on the climbs."
                            : "Matched to a flat route for an even, easy ride.")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                }
                .card()
            }
            .buttonStyle(.plain)
        }
    }
}

/// The route picker's filter: All, each style, then the Gravel and Cobbles surfaces.
struct RouteFilterChips: View {
    @Binding var filter: RouteFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                button(.all)
                ForEach(RouteStyle.allCases) { button(.style($0)) }
                Divider().frame(height: 18)
                ForEach(RouteFilter.surfaces) { button(.surface($0)) }
            }
        }
    }

    private func button(_ value: RouteFilter) -> some View {
        let selected = filter == value
        return Button { filter = value } label: {
            Text(value.title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, 6)
                .foregroundStyle(selected ? Theme.onAccent : Theme.textPrimary)
                .background(selected ? Theme.accent : Theme.subtleFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.style == nil && value != .all ? "\(value.title) routes" : value.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#Preview("Route filter chips") {
    @Previewable @State var filter = RouteFilter.surface(.gravel)
    RouteFilterChips(filter: $filter).padding().background(Theme.background)
}

struct RouteCard: View {
    @Environment(AppSession.self) private var app
    let route: Route

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Label(route.style.title, systemImage: route.style.symbol)
                    .font(.sectionLabel)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                RouteBadgeSeal(badge: app.routeBadge(for: route.id))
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
                Label("\(route.climbs.count) climbs", systemImage: "mountain.2")
            }
            .font(.monoCaption)
            .foregroundStyle(Theme.textSecondary)
            if let roughest = route.surfaceShares.first, roughest.metres >= 1000 {
                Label("\(roughest.surface.title) \(Format.km(roughest.metres))", systemImage: roughest.surface.symbol)
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

#Preview("Zephyr Ride routes") {
    NavigationStack { RoutePickerView() }
        .environment(AppSession.preview())
        .frame(width: 900, height: 700)
}
