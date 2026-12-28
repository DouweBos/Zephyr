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
    @State private var showsWorkouts = false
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
                RideSummaryCard(ride: ride, planChanges: app.lastRideChanges.map(\.message), records: app.lastRideRecords,
                                progress: app.lastRideProgress) { app.closeZephyrRide() }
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
        .onKeyPress("w") { showsWorkouts.toggle(); return .handled }
        .onKeyPress("l") { ride.markLap(); return .handled }
        .onKeyPress("e") { ride.extendInterval(); return .handled }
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
                    if let kilometre = ride.climbKilometre {
                        // The board just passed: kilometres to the top and this one's gradient.
                        Text("\(kilometre.kmToGo) km to the top, this km \(Int((kilometre.grade * 100).rounded()))%")
                            .font(.monoCaption)
                            .foregroundStyle(Theme.warning)
                    } else if let climb = ride.upcomingClimb {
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
            if showsControls || ride.phase == .ready || showsWorkouts {
                RideControls(ride: ride, cameraCycle: $cameraCycle, showsWorkouts: $showsWorkouts, isFullScreen: isFullScreen)
                    .transition(.opacity)
            }
        }
        .padding(Theme.Spacing.lg)
        .overlay(alignment: .top) {
            if let announcement = ride.announcement, announcement.kind == .levelUp, let level = announcement.level {
                // A new level is a moment of its own, in the upper third so the road and the numbers stay in view.
                LevelUpMoment(level: level, unlock: announcement.unlock)
                    .padding(.top, 120)
                    .transition(.opacity)
            } else if let announcement = ride.announcement {
                RideAnnouncementToast(announcement: announcement)
                    .padding(.top, Theme.Spacing.lg)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.4), value: ride.announcement)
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

#Preview("Zephyr Ride, riding") {
    let app = AppSession.preview()
    app.startZephyrRide(route: RouteLibrary.all[7])
    return ZephyrRideView()
        .environment(app)
        .frame(width: 1100, height: 680)
}
