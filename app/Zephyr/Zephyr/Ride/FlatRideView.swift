// Ride/FlatRideView.swift
// Zephyr
//
// Zephyr Ride without a 3D view, when Zephyr World isn't drawing: big numbers, the map, the group, the workout and the
// profile ahead in calm cards, the HUD's controls floating at the bottom. The ride itself is the same.

import SwiftUI
import ZephyrKit

struct FlatRideView: View {
    let ride: ZephyrRideSession
    @Binding var showsWorkouts: Bool
    let isFullScreen: Bool
    var layout = RideHUDLayout.standard
    @AppStorage("rideMinimapZoom") private var zoom = MinimapFrame.Zoom.nearby

    var body: some View {
        Group {
            switch layout {
            case .simple: simple
            case .advanced: advanced
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .environment(\.floatsOverWorld, false)
        .rideAnnouncements(ride)
        .rideEventOverlays(ride)
    }

    /// Simple: the big numbers and the ride's averages, the event's card, the workout, the junction and the controls.
    private var simple: some View {
        VStack(spacing: Theme.Spacing.md) {
            SimpleRideNumbers(ride: ride).frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Spacer()
                RideEventSide(ride: ride)
            }
            Spacer(minLength: 0)
            RideWorkoutSection(ride: ride)
            if let junction = ride.junctionAhead {
                JunctionCard(name: junction.name, metres: junction.metres, turn: ride.nextTurn ?? .straight) { ride.setTurn($0) }
            }
            controls
        }
    }

    private var controls: some View {
        RideControls(ride: ride, showsWorkouts: $showsWorkouts, isFullScreen: isFullScreen, overWorld: false)
            .environment(\.floatsOverWorld, true)
    }

    private var advanced: some View {
        VStack(spacing: Theme.Spacing.md) {
            FlatRideNumbers(ride: ride, showsGraph: true)
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                map
                VStack(alignment: .trailing, spacing: Theme.Spacing.md) {
                    if !ride.standings.isEmpty {
                        RiderListCard(standings: ride.standings, draft: ride.draft, draftWatts: ride.draftWatts, floating: false,
                                      partner: ride.partner)
                    }
                    RideEventSide(ride: ride)
                    RideSegmentCards(ride: ride)
                    SurfaceAnnouncer { ride.stretch }
                    Spacer(minLength: 0)
                }
                .frame(width: 320)
            }
            RideWorkoutSection(ride: ride)
            RideProfileCard(ride: ride, height: 80)
            if let junction = ride.junctionAhead {
                JunctionCard(name: junction.name, metres: junction.metres, turn: ride.nextTurn ?? .straight) { ride.setTurn($0) }
            }
            controls
        }
    }

    private var map: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("MAP").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Spacer()
                Button {
                    zoom = zoom == .nearby ? .route : .nearby
                } label: {
                    Label(zoom == .nearby ? "Whole route" : "Nearby", systemImage: zoom == .nearby ? "map" : "scope")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(zoom == .nearby ? "Show the whole route" : "Show nearby")
            }
            // The ride's distance isn't observed (it moves at 20 Hz), so the map reads it on its own clock. It's the
            // companion's map at the card's scale: up the road, the segments and climbs named, the ground painted sharp.
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                RideMinimap(route: ride.route, distance: ride.distance, zoom: zoom,
                            pack: ride.group.bots.filter(\.isOnRoad).map(\.distance), rivals: ride.rivalDistances,
                            placements: ride.workout?.placements ?? [],
                            junction: ride.freeRide?.nextJunction(), turnRoad: RideMinimapCard.turnRoad(ride.freeRide),
                            course: ride.group.run.map { EventCourseLayout(run: $0, route: ride.route, riders: ride.group.riders.count) },
                            style: .flat)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
            }
            .frame(minHeight: 200, maxHeight: .infinity)
        }
        .card(padding: Theme.Spacing.md)
        .onAppear { MinimapBackdrop.warm() }
    }
}

/// The ride's numbers, big: power first in the hero numerals, then heart rate, cadence and speed, and the ride so far.
struct FlatRideNumbers: View {
    let ride: ZephyrRideSession
    /// Advanced: the whole ride so far, drawn small between the live numbers and the ride's totals.
    var showsGraph = false

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.xl) {
            metric("Power", ride.displayPower.map(String.init) ?? "–", "W", font: .metricHero)
            metric("Heart rate", ride.metrics.heartRate.map { "\(Int($0))" } ?? "–", "bpm", font: .metricLarge)
            metric("Cadence", ride.metrics.cadence.map { "\(Int($0))" } ?? "–", "rpm", font: .metricLarge)
            metric("Speed", String(format: "%.1f", ride.speed * 3.6), "km/h", font: .metricLarge)
            if let gear = ride.shownGear { metric("Gear", "\(gear)", "/ \(VirtualGears.count)", font: .metricLarge) }
            Spacer(minLength: 0)
            if showsGraph, ride.recorder.seconds > 1 {
                RideTraceChart(streams: ride.streamsSoFar, height: 52)
                    .frame(minWidth: 180, maxWidth: 360)
                    .layoutPriority(-1)
            }
            Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.lg, verticalSpacing: Theme.Spacing.sm) {
                GridRow {
                    metric("Distance", String(format: "%.1f", ride.ridden / 1000), "km", font: .metric)
                    metric("Time", Format.clock(ride.recorder.seconds), "", font: .metric)
                }
                GridRow {
                    metric("Grade", String(format: "%.1f", ride.grade * 100), "%", font: .metric)
                    metric("Climbed", "\(Int(ride.climbed))", "m", font: .metric)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Spacing.lg)
    }

    private func metric(_ label: String, _ value: String, _ unit: String, font: Font) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(font).foregroundStyle(Theme.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
                Text(unit).font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Flat ride view, workout") {
    let app = AppSession.preview()
    app.startZephyrRide(route: RouteLibrary.all[7])
    if let template = WorkoutLibrary.templates(in: .threshold).first { app.startWorkoutInRide(template) }
    return FlatRideView(ride: app.zephyrRide!, showsWorkouts: .constant(false), isFullScreen: false)
        .environment(app)
        .frame(width: 1200, height: 800)
}

#Preview("Flat ride view, simple") {
    let app = AppSession.preview()
    app.startZephyrRide(route: RouteLibrary.all[7])
    if let template = WorkoutLibrary.templates(in: .threshold).first { app.startWorkoutInRide(template) }
    return FlatRideView(ride: app.zephyrRide!, showsWorkouts: .constant(false), isFullScreen: false,
                        layout: .simple)
        .environment(app)
        .frame(width: 1200, height: 800)
}

#Preview("Flat ride view, free ride") {
    let app = AppSession.preview()
    app.startZephyrRide(route: AppSession.freeRideStart.route)
    return FlatRideView(ride: app.zephyrRide!, showsWorkouts: .constant(false), isFullScreen: false)
        .environment(app)
        .frame(width: 1200, height: 800)
}
