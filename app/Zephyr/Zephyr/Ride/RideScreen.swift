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
    @State private var isFullScreen = false
    @AppStorage(ZephyrPreferences.Key.showsNameTags) private var showsNameTags = true
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            RideWorldView(route: { ride.route }, distance: { ride.distance },
                          cadence: { ride.isPaused ? 0 : ride.metrics.cadence ?? 0 }, speed: { ride.speed },
                          power: { ride.isPaused ? nil : ride.metrics.power }, ftp: ride.ftp, group: { ride.group },
                          atmosphere: { ride.atmosphere }, cameraCycle: cameraCycle, look: app.training.profile.riderLook,
                          showsNameTags: showsNameTags, title: ride.title, isRide: true, onLoad: { ride.worldLoading($0) })
                .ignoresSafeArea()
            if ride.phase == .finished {
                RideSummaryCard(ride: ride, planChanges: app.lastRideChanges.map(\.message)) { app.closeZephyrRide() }
            } else if !ride.isWorldReady {
                LoadingWorldCard(load: ride.world, title: ride.title, startsWhenReady: ride.startsWhenReady,
                                 start: { ride.start() }, close: { app.closeZephyrRide() })
            } else {
                overlay
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .rideSound(ride)
        .onKeyPress(.space) {
            if ride.phase == .ready { ride.start() } else { ride.togglePause() }
            return .handled
        }
        .onKeyPress(.leftArrow) { turnOrCycle(.left) }
        .onKeyPress(.rightArrow) { turnOrCycle(.right) }
        .onKeyPress("c") { cameraCycle += 1; return .handled }
        .onKeyPress(.upArrow) { ride.adjustIntensity(up: true); return .handled }
        .onKeyPress(.downArrow) { ride.adjustIntensity(up: false); return .handled }
        .onChange(of: ride.metrics.cadence) { ride.noticePedalling() }
        .onChange(of: ride.metrics.power) { ride.noticePedalling() }
        .onContinuousHover { _ in
            lastActivity = .now
            withAnimation { showsControls = true }
        }
        #if os(macOS)
        .onAppear { app.hostRideRemote() }
        .background(RideWindowReader())
        .onDisappear {
            app.stopHostingRideRemote()
            RideWindow.rideEnded()
        }
        .onKeyPress(.escape) {
            guard RideWindow.isFullScreen else { return .ignored }
            RideWindow.toggle()
            return .handled
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in isFullScreen = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in isFullScreen = false }
        .toolbar(.hidden, for: .windowToolbar)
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
                if !ride.standings.isEmpty { RiderListCard(standings: ride.standings, draft: ride.draft, partner: ride.partner) }
                RideNumbers(items: [
                    .init(label: "Distance", value: String(format: "%.1f", ride.ridden / 1000), unit: "km"),
                    .init(label: "Climbed", value: "\(Int(ride.climbed))", unit: "m"),
                    .init(label: "Time", value: Format.clock(ride.recorder.seconds), unit: ""),
                    .init(label: "Grade", value: String(format: "%.1f", ride.grade * 100), unit: "%")
                ])
            }
            HStack(alignment: .top) {
                SurfaceAnnouncer { ride.stretch }
                Spacer()
                VStack(alignment: .trailing, spacing: Theme.Spacing.sm) {
                    segment
                    RideMinimapCard(ride: ride)
                }
            }
            Spacer()
            if let junction = ride.junctionAhead {
                JunctionCard(name: junction.name, metres: junction.metres, turn: ride.nextTurn ?? .straight) { ride.setTurn($0) }
            }
            if let player = ride.player, player.isFinished {
                Label("Workout done: riding on. End the ride when you're ready.", systemImage: "checkmark.circle.fill")
                    .font(.rowTitle)
                    .foregroundStyle(Theme.success)
                    .padding(Theme.Spacing.md)
                    .glass(in: Capsule())
            } else if let player = ride.player, let template = ride.template {
                RideWorkoutCard(player: player, steps: template.steps(for: .indoor), ftp: ride.ftp,
                                intervalAverage: player.currentIndex.flatMap { ride.tracker.averageWatts(in: $0) })
            }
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

    /// The pass under way, then its result at the finish line; one line each in a workout, so intervals keep the eye.
    @ViewBuilder private var segment: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.sm) {
            if let live = ride.liveSegment {
                SegmentLiveCard(live: live, ghost: ride.ghostDelta(live), compact: ride.isInWorkout)
            }
            if let result = ride.segmentResult {
                SegmentResultBanner(effort: result, previousBest: ride.previousBest(on: result.segmentID, before: result),
                                    compact: ride.isInWorkout)
                    .transition(.opacity)
            }
        }
        .animation(.default, value: ride.segmentResult?.id)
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
                GlassIconButton(symbol: "person.text.rectangle", label: showsNameTags ? "Hide names" : "Show names",
                                isOn: showsNameTags) { showsNameTags.toggle() }
                RideConditionsMenu(conditions: ride.conditions)
                #if os(macOS)
                GlassIconButton(symbol: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                label: isFullScreen ? "Leave full screen" : "Full screen") { RideWindow.toggle() }
                #endif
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

/// After the ride: what it was, saved or too short to keep.
struct RideSummaryCard: View {
    let ride: ZephyrRideSession
    /// What the plan changed because of this ride.
    var planChanges: [String] = []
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
                if let compliance = ride.compliance { ComplianceSummaryView(compliance: compliance) }
                if let efforts = activity.segmentEfforts { SegmentEffortsCard(efforts: efforts, history: ride.history) }
                if let session = ride.plannedSession {
                    Label("\(session.title) is done in your plan; the ride counts toward your fitness.", systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.success)
                }
                ForEach(planChanges, id: \.self) { change in
                    Label(change, systemImage: "arrow.triangle.2.circlepath").font(.subheadline).foregroundStyle(Theme.textPrimary)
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
