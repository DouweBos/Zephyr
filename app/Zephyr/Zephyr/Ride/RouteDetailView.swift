// Ride/RouteDetailView.swift
// Zephyr
//
// A route before riding it: its profile and climbs, or a workout laid along it with the hard parts on the climbs;
// the pacers to start with; the trainer; Start (free ride, or the workout).

import SwiftUI
import ZephyrKit

struct RouteDetailView: View {
    @Environment(AppSession.self) private var app
    @State private var route: Route?
    @State private var matched: RouteWorkout?
    @State private var fit: RouteSuggestion.Fit?
    @State private var suggestions: [RouteSuggestion] = []
    @State private var matching = false
    let workout: WorkoutTemplate?
    let session: PlannedSession?

    init(route: Route) {
        _route = State(initialValue: route)
        workout = nil
        session = nil
    }

    init(workout: WorkoutTemplate, session: PlannedSession?) {
        self.workout = workout
        self.session = session
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                if matching || route == nil {
                    ProgressView("Finding the route that fits")
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else if let route {
                    if let fit, workout != nil { whyThisRoute(fit) }
                    overview(route)
                    pacerStart(route)
                    if let island = ClimbRoutes.island(for: route) { ClassicClimbDetailCard(route: route, island: island) }
                    if app.importedRoutes.isImported(route) { ImportedRouteAttribution() }
                    climbs(route)
                    if !route.segments.isEmpty {
                        RouteSegmentsCard(segments: route.segments, history: SegmentHistory(activities: app.training.activities))
                    }
                    if !route.surfaceShares.isEmpty { surfaces(route) }
                }
                TrainerPairingView(trainer: app.trainer, roadFeel: app.trainerFeel) { app.setRoadFeel($0, strength: $1) }.card()
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(workout?.name ?? route?.name ?? "Zephyr Ride")
        .toolbar {
            if workout != nil {
                ToolbarItem {
                    Menu {
                        ForEach(EngineRoutes.rideable) { option in
                            Button(option.name) { Task { await match(on: [option]) } }
                        }
                    } label: {
                        Label("Route", systemImage: "map")
                    }
                    .disabled(matching)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button(isConnected ? "Start" : "Start without a trainer") { start() }
                    .buttonStyle(.borderedProminent)
                    .disabled(route == nil || matching)
            }
        }
        .task {
            if workout != nil, matched == nil { await match(on: EngineRoutes.rideable) }
        }
        .task(id: route?.id) { EngineRoutes.prewarm(route) }
    }

    private var isConnected: Bool {
        if case .connected = app.trainer.state { return true }
        return false
    }

    private func overview(_ route: Route) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.xl) {
                MetricTile(label: "Distance", value: Format.km(matched?.distanceM ?? route.lengthM))
                MetricTile(label: "Climbing", value: "\(Int(route.gainM)) m")
                MetricTile(label: "Style", value: route.style.title)
                if let matched, case .climbs = fit {
                    MetricTile(label: "Hard on climbs", value: "\(Int((matched.hardOnClimbs * 100).rounded()))%")
                }
            }
            if let badge = app.routeBadge(for: route.id) { RouteBadgeLine(badge: badge) }
            if let matched {
                Text("\(route.name), starting \(Format.km(matched.startM)) in.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                ElevationProfileView(route: route, range: matched.startM...(matched.startM + matched.distanceM),
                                     placements: matched.placements, height: 160)
                SurfaceStripView(route: route, range: matched.startM...(matched.startM + matched.distanceM))
            } else {
                ElevationProfileView(route: route, height: 160)
                SurfaceStripView(route: route)
            }
            if !route.surfaceShares.isEmpty { SurfaceSharesView(route: route) }
        }
        .card()
    }

    private func climbs(_ route: Route) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Climbs").font(.headline).foregroundStyle(Theme.textPrimary)
            if route.climbs.isEmpty {
                Text("No climbs: a route for steady power and speed.").font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            ForEach(Array(route.climbs.enumerated()), id: \.offset) { index, climb in
                HStack {
                    Text("Climb \(index + 1)").font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Text("at \(Format.km(climb.startM))").font(.caption).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text("\(Format.km(climb.lengthM)) · \(percent(climb.averageGrade)) avg · \(percent(climb.maxGrade)) max")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }

    /// The named sectors off the asphalt, in the order they're ridden.
    private func surfaces(_ route: Route) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Surfaces").font(.headline).foregroundStyle(Theme.textPrimary)
            ForEach(route.surfaces.filter { $0.name != nil }, id: \.startM) { sector in
                HStack {
                    Image(systemName: sector.surface.symbol).foregroundStyle(sector.surface.color).accessibilityHidden(true)
                    Text(sector.name ?? "").font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Text("at \(Format.km(sector.startM))").font(.caption).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text("\(sector.surface.title) · \(Format.km(sector.lengthM))").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Rough surfaces roll slower; a Tacx NEO shakes the bike for them.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private func percent(_ grade: Double) -> String { String(format: "%.1f%%", grade * 100) }

    /// Why the route suits the session, and the next best ones to pick instead.
    private func whyThisRoute(_ fit: RouteSuggestion.Fit) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label(Self.headline(fit), systemImage: Self.symbol(fit)).font(.headline).foregroundStyle(Theme.textPrimary)
            Text(Self.reason(fit)).font(.subheadline).foregroundStyle(Theme.textSecondary)
            if suggestions.count > 1 {
                HStack(spacing: Theme.Spacing.sm) {
                    Text("Also fits").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                    ForEach(suggestions) { option in
                        let selected = option.id == route?.id
                        Button { choose(option) } label: {
                            Text(option.route.name)
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, Theme.Spacing.md)
                                .padding(.vertical, 6)
                                .foregroundStyle(selected ? Theme.onAccent : Theme.textPrimary)
                                .background(selected ? Theme.accent : Theme.subtleFill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    static func headline(_ fit: RouteSuggestion.Fit) -> String {
        switch fit {
        case .climbs: "Climbs for the efforts"
        case .flat: "Flat and steady"
        case .sprints: "Sprints on the sprints"
        }
    }

    static func symbol(_ fit: RouteSuggestion.Fit) -> String {
        switch fit {
        case .climbs: "mountain.2"
        case .flat: "road.lanes"
        case .sprints: "bolt.fill"
        }
    }

    /// In ERG the gradient only sets the speed, so it's said plainly what the terrain is for.
    static func reason(_ fit: RouteSuggestion.Fit) -> String {
        switch fit {
        case .climbs(let share):
            "\(Int((share * 100).rounded()))% of the hard work lands on climbs, so the intervals ride like the real thing. "
                + "In ERG the trainer holds your target either way."
        case .flat(let gain):
            "An easy ride on flat roads: \(Int(gain.rounded())) m of climbing per km and no walls, so the power stays even "
                + "and the group stays together."
        case let .sprints(landed, of, gain):
            "\(landed) of \(of) sprints start on a sprint segment, under its banner, on flat roads with \(Int(gain.rounded())) m "
                + "of climbing per km. They're timed too, even in ERG."
        }
    }

    private func choose(_ option: RouteSuggestion) {
        matched = option.workout
        fit = option.fit
        route = option.route
    }

    /// Matching tries every start on every route; off the main actor so the page stays responsive.
    private func match(on routes: [Route]) async {
        guard let workout else { return }
        matching = true
        let ftp = app.training.ftp, physics = app.ridePhysics
        let found = await Task.detached(priority: .userInitiated) {
            RouteWorkout.suggestions(for: workout, ftp: ftp, physics: physics, routes: routes)
        }.value
        // Picking one route by hand keeps the suggestions to go back to.
        if routes.count > 1 { suggestions = found }
        if let first = found.first { choose(first) }
        matching = false
    }

    /// A pacer whose route this is, or for a steady session the pacer nearest its target, ridden on the road; an interval
    /// session offers none.
    @ViewBuilder private func pacerStart(_ route: Route) -> some View {
        if let workout {
            if let pacer = app.pacer(for: workout) {
                PacerPicker(pacers: [pacer], title: "Ride it with a pacer",
                            detail: "Ride the session on the road in \(pacer.name)'s group instead of ERG, on their route; the "
                                + "workout still shows and counts.") { pacer in
                    Task { await app.rideWithPacer(pacer, template: workout, session: session) }
                }
            }
        } else {
            let here = app.pacers().filter { $0.routeID == route.id }
            if !here.isEmpty {
                PacerPicker(pacers: here, title: "Ride with a pacer",
                            detail: "This is their route all day: start at the back of their group where they are right now.") {
                    pacer in Task { await app.rideWithPacer(pacer) }
                }
            }
        }
    }

    private func start() {
        guard let route else { return }
        Task { await app.startZephyrRideWhenReady(route: route, workout: workout == nil ? nil : matched, template: workout, session: session) }
    }
}

#Preview("Route detail") {
    NavigationStack { RouteDetailView(route: EngineRoutes.all[7]) }
        .environment(AppSession.preview())
        .frame(width: 900, height: 760)
}

#Preview("Route detail, workout") {
    NavigationStack { RouteDetailView(workout: WorkoutLibrary.templates(in: .threshold)[0], session: nil) }
        .environment(AppSession.preview())
        .frame(width: 900, height: 760)
}

#Preview("Route detail, recovery") {
    NavigationStack { RouteDetailView(workout: WorkoutLibrary.templates(in: .recovery)[0], session: nil) }
        .environment(AppSession.preview())
        .frame(width: 900, height: 760)
}
