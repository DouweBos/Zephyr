// Ride/RideScreen.swift
// Zephyr
//
// Riding Zephyr Ride: the world fills the window, the numbers float over it in glass, keys and the iPhone drive it.

import SwiftUI
import ZephyrKit

struct RideScreen: View {
    @Environment(AppSession.self) private var app
    let ride: ZephyrRideSession
    @State private var cameraCycle = 0
    @State private var showsControls = true
    @State private var lastActivity = Date.now
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            RideWorldView(route: { ride.route }, distance: { ride.distance },
                          cadence: { ride.isPaused ? 0 : ride.metrics.cadence ?? 0 }, speed: { ride.speed },
                          power: { ride.isPaused ? nil : ride.metrics.power }, ftp: ride.ftp, group: { ride.group },
                          cameraCycle: cameraCycle, title: ride.title, isRide: true)
                .ignoresSafeArea()
            if ride.phase == .finished {
                RideSummaryCard(ride: ride) { app.closeZephyrRide() }
            } else {
                overlay
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .onKeyPress(.space) {
            if ride.phase == .ready { ride.start() } else { ride.togglePause() }
            return .handled
        }
        .onKeyPress(.leftArrow) { turnOrCycle(.left) }
        .onKeyPress(.rightArrow) { turnOrCycle(.right) }
        .onKeyPress("c") { cameraCycle += 1; return .handled }
        .onKeyPress(.upArrow) { ride.adjustIntensity(up: true); return .handled }
        .onKeyPress(.downArrow) { ride.adjustIntensity(up: false); return .handled }
        .onContinuousHover { _ in
            lastActivity = .now
            withAnimation { showsControls = true }
        }
        #if os(macOS)
        .onAppear { app.hostRideRemote() }
        .onDisappear { app.stopHostingRideRemote() }
        #endif
        .task {
            // Controls fade after 3 s without the pointer moving, so the road has the screen.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Date.now.timeIntervalSince(lastActivity) > 3, ride.phase == .riding { withAnimation { showsControls = false } }
            }
        }
    }

    /// Riding free the arrows pick the next turn (again to go straight on); otherwise they change the camera.
    private func turnOrCycle(_ turn: Turn) -> KeyPress.Result {
        if ride.freeRide != nil {
            ride.setTurn(ride.nextTurn == turn ? .straight : turn)
        } else {
            cameraCycle += 1
        }
        return .handled
    }

    private var overlay: some View {
        VStack(spacing: Theme.Spacing.md) {
            HStack(alignment: .top) {
                RideNumbers(items: [
                    .init(label: "Power", value: ride.displayPower.map { "\($0)" } ?? "–", unit: "W"),
                    .init(label: "Heart rate", value: ride.metrics.heartRate.map { "\(Int($0))" } ?? "–", unit: "bpm"),
                    .init(label: "Cadence", value: ride.metrics.cadence.map { "\(Int($0))" } ?? "–", unit: "rpm"),
                    .init(label: "Speed", value: String(format: "%.1f", ride.speed * 3.6), unit: "km/h")
                ])
                Spacer()
                // The group beside the numbers, so the road ahead stays clear.
                if !ride.standings.isEmpty { RiderListCard(standings: ride.standings, draft: ride.draft) }
                RideNumbers(items: [
                    .init(label: "Distance", value: String(format: "%.1f", ride.ridden / 1000), unit: "km"),
                    .init(label: "Climbed", value: "\(Int(ride.climbed))", unit: "m"),
                    .init(label: "Time", value: Format.clock(ride.recorder.seconds), unit: ""),
                    .init(label: "Grade", value: String(format: "%.1f", ride.grade * 100), unit: "%")
                ])
            }
            SurfaceAnnouncer { ride.stretch }
            Spacer()
            if let junction = ride.junctionAhead {
                JunctionCard(name: junction.name, metres: junction.metres, turn: ride.nextTurn ?? .straight) { ride.setTurn($0) }
            }
            if let player = ride.player { RideIntervalCard(player: player) }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack {
                    Text(ride.title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    if ride.lap > 1 { Text("Lap \(ride.lap)").font(.monoCaption).foregroundStyle(Theme.textSecondary) }
                    Spacer()
                    if let climb = ride.upcomingClimb {
                        Text("Climb: \(Format.km(climb.lengthM)) at \(Int((climb.averageGrade * 100).rounded()))%")
                            .font(.monoCaption)
                            .foregroundStyle(Theme.warning)
                    }
                }
                ElevationProfileView(route: ride.route, range: profileWindow, placements: ride.workout?.placements ?? [],
                                     position: ride.distance, height: 54)
                SurfaceStripView(route: ride.route, range: profileWindow, height: 4)
            }
            .padding(Theme.Spacing.md)
            .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
            if showsControls || ride.phase == .ready { controls.transition(.opacity) }
        }
        .padding(Theme.Spacing.lg)
    }

    /// Five kilometres around the rider, so climbs read at a glance.
    private var profileWindow: ClosedRange<Double> {
        let start = max(0, ride.distance - 1000)
        return start...(start + 5000)
    }

    private var controls: some View {
        HStack(spacing: Theme.Spacing.md) {
            if ride.phase == .ready {
                Button { ride.start() } label: {
                    Label(ride.isTrainerConnected ? "Start riding" : "Start without a trainer", systemImage: "play.fill")
                        .padding(.horizontal, Theme.Spacing.md)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                GlassIconButton(symbol: "xmark", label: "Close") { app.closeZephyrRide() }
            } else {
                GlassIconButton(symbol: ride.isPaused ? "play.fill" : "pause.fill", label: ride.isPaused ? "Resume" : "Pause") {
                    ride.togglePause()
                }
                if ride.player != nil {
                    GlassIconButton(symbol: "minus", label: "Lower the target 5%") { ride.adjustIntensity(up: false) }
                    GlassIconButton(symbol: "plus", label: "Raise the target 5%") { ride.adjustIntensity(up: true) }
                    GlassIconButton(symbol: ride.isErg ? "lock.fill" : "lock.open", label: ride.isErg ? "Ride the road" : "Hold the target",
                                    isOn: ride.isErg) { ride.toggleErg() }
                    GlassIconButton(symbol: "forward.end.fill", label: "Skip interval") { ride.skipInterval() }
                }
                GlassIconButton(symbol: "video", label: "Change camera") { cameraCycle += 1 }
                GlassIconButton(symbol: "flag.checkered", label: "End ride", tint: Theme.danger) { ride.finish() }
            }
            if app.rideRemoteHost.phones > 0 {
                Label("iPhone", systemImage: "iphone")
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, Theme.Spacing.sm)
                    .accessibilityLabel("iPhone connected as a remote")
            }
        }
        .padding(Theme.Spacing.sm)
        .glass(in: Capsule())
    }
}

/// A column of live numbers in glass.
struct RideNumbers: View {
    struct Item { let label: String, value: String, unit: String }
    let items: [Item]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            ForEach(items, id: \.label) { item in
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.label.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(item.value).font(.metric).foregroundStyle(Theme.textPrimary)
                        Text(item.unit).font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Theme.Spacing.md)
        .frame(minWidth: 130, alignment: .leading)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
    }
}

/// The current interval of a workout ride: target, countdown, what's next.
struct RideIntervalCard: View {
    let player: WorkoutPlayer

    var body: some View {
        HStack(spacing: Theme.Spacing.xl) {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.current?.label ?? "Done").font(.rowTitle).foregroundStyle(Theme.textPrimary)
                Text(player.targetWatts.map { "\($0) W" } ?? "All out")
                    .font(.metricLarge)
                    .foregroundStyle(Theme.textPrimary)
                if let note = Self.note(player.ergStatus) { Text(note).font(.caption).foregroundStyle(Theme.warning) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Left").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Text(Format.clock(player.timeLeftInInterval)).font(.metric).foregroundStyle(Theme.textPrimary)
            }
            if let next = player.next {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                    Text(next.label).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Text(player.nextTargetWatts.map { "\($0) W" } ?? "All out").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .padding(Theme.Spacing.md)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .accessibilityElement(children: .combine)
    }
}

extension RideIntervalCard {
    /// Why the trainer isn't holding the target: the world's road takes over.
    static func note(_ status: WorkoutPlayer.ErgStatus) -> String? {
        switch status {
        case .holding, .paused: nil
        case .off: "Riding the road"
        case .allOut: "All out: riding the road"
        case .eased: "Cadence low: ERG eased, riding the road"
        }
    }
}

/// After the ride: what it was, saved or too short to keep.
struct RideSummaryCard: View {
    let ride: ZephyrRideSession
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            Text(ride.savedActivity == nil ? "Ride not saved" : "Ride saved").font(.title2.bold()).foregroundStyle(Theme.textPrimary)
            if let activity = ride.savedActivity {
                HStack(spacing: Theme.Spacing.xl) {
                    MetricTile(label: "Time", value: Format.clock(activity.durationSec))
                    MetricTile(label: "Distance", value: Format.km(activity.distanceM ?? 0))
                    MetricTile(label: "Climbed", value: "\(Int(activity.elevationM ?? 0)) m")
                    MetricTile(label: "Load", value: Format.tss(activity.tss ?? 0))
                    MetricTile(label: "NP", value: Format.watts(activity.normalizedPower))
                }
            } else {
                Text("Rides shorter than a minute aren't kept.").foregroundStyle(Theme.textSecondary)
            }
            Button("Done", action: done).buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(Theme.Spacing.xl)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
    }
}

#Preview("Zephyr Ride, riding") {
    let app = AppSession.preview()
    app.startZephyrRide(route: RouteLibrary.all[7])
    return ZephyrRideView()
        .environment(app)
        .frame(width: 1100, height: 680)
}
