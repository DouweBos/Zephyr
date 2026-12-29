// Ride/RideScreen.swift
// Zephyr
//
// Riding Zephyr Ride: the world fills the window, the numbers float over it in glass, keys and the iPhone drive it.

import SwiftUI
import ZephyrKit

struct RideScreen: View {
    @Environment(AppSession.self) private var app
    let ride: ZephyrRideSession
    @State private var showsControls = true
    @State private var lastActivity = Date.now
    @State private var isFullScreen = false
    @State private var showsWorkouts = false
    @AppStorage(ZephyrPreferences.Key.showsNameTags) private var showsNameTags = true
    @AppStorage(ZephyrPreferences.Key.rideHUDLayout) private var layout = RideHUDLayout.standard
    @FocusState private var focused: Bool
    /// Zephyr World draws the ride; without it, once it's gone, or when the rider chose it, the flat ride view does.
    @State private var showsWorld = RideScreen.opensWorld(available: RideScreen.worldAvailable,
                                                          prefersFlat: ZephyrPreferences.ridesFlat())

    var body: some View {
        ZStack {
            if showsWorld { world } else { Theme.background.ignoresSafeArea() }
            if ride.phase == .finished {
                RideSummaryCard(ride: ride, planChanges: app.lastRideChanges.map(\.message), records: app.lastRideRecords,
                                progress: app.lastRideProgress) { app.closeZephyrRide() }
            } else if ride.isWatching, !ride.isCleanView {
                RaceWatchOverlay(ride: ride).padding(Theme.Spacing.lg)
            } else if !showsWorld {
                FlatRideView(ride: ride, showsWorkouts: $showsWorkouts, isFullScreen: isFullScreen, layout: layout)
            } else if !ride.isWorldReady {
                LoadingWorldCard(load: ride.world, title: ride.title, startsWhenReady: ride.startsWhenReady,
                                 penSeconds: ride.penSeconds, start: { ride.start() }, close: { app.closeZephyrRide() })
            } else if ride.isCleanView {
                CleanViewHint(since: ride.cleanViewSince)
            } else {
                overlay
            }
        }
        .onAppear { if !showsWorld { ride.worldLoading(.ready) } }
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
        .onKeyPress("c") { ride.cycleCamera(); return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "123456")) { press in
            guard let camera = press.characters.first.flatMap(RideCamera.init(key:)) else { return .ignored }
            ride.setCamera(camera)
            return .handled
        }
        .onKeyPress("w") { showsWorkouts.toggle(); return .handled }
        .onKeyPress("p") {
            guard showsWorld else { return .ignored }
            ride.snapPhoto()
            return .handled
        }
        .onKeyPress("h") {
            guard showsWorld else { return .ignored }
            ride.toggleCleanView()
            return .handled
        }
        .onKeyPress("l") { ride.markLap(); return .handled }
        .onKeyPress("v") { layout = layout.toggled; return .handled }
        .onKeyPress("e") { ride.extendInterval(); return .handled }
        .onKeyPress(.upArrow) { ride.adjustIntensity(up: true); return .handled }
        .onKeyPress(.downArrow) { ride.adjustIntensity(up: false); return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "-=+")) { press in
            ride.shift(up: press.characters != "-")
            return ride.canShift ? .handled : .ignored
        }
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
            if ride.isCleanView {
                ride.setCleanView(false)
                return .handled
            }
            if ride.isWatching {
                ride.stopWatching()
                return .handled
            }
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

    #if os(macOS)
    static var worldAvailable: Bool { ZephyrWorld.isAvailable }
    #else
    static let worldAvailable = false
    #endif

    /// A ride opens in Zephyr World only when it's there and the rider hasn't chosen the flat view.
    static func opensWorld(available: Bool, prefersFlat: Bool) -> Bool { available && !prefersFlat }

    @ViewBuilder private var world: some View {
        #if os(macOS)
        ZephyrWorldView(route: { ride.route }, distance: { ride.distance },
                        cadence: { ride.isPaused ? 0 : ride.metrics.cadence ?? 0 }, speed: { ride.speed },
                        power: { ride.isPaused ? nil : ride.metrics.power }, ftp: ride.ftp, group: { ride.group },
                        watching: { ride.watchedRiderID }, atmosphere: { ride.atmosphere }, camera: { ride.worldCamera },
                        look: app.training.profile.riderLook,
                        showsNameTags: showsNameTags && ride.showsWorldOverlays, gallery: ride.gallery, title: ride.title,
                        onLoad: { ride.worldLoading($0) }, onGone: worldWent)
            .ignoresSafeArea()
        #endif
    }

    /// Zephyr World quit, never connected or stalled: the flat view takes over and a ride waiting for it can start.
    private func worldWent() {
        ride.worldLoading(.ready)
        showsWorld = false
    }

    /// Riding free the arrows pick the next turn (again to go straight on); otherwise they change the camera.
    private func turnOrCycle(_ turn: Turn) -> KeyPress.Result {
        if ride.isWatching {
            ride.watchStep(ahead: turn == .left)
        } else if ride.freeRide != nil {
            ride.setTurn(ride.nextTurn == turn ? .straight : turn)
        } else {
            ride.cycleCamera()
        }
        return .handled
    }

    /// The virtual gear under the speed, while it sets the trainer.
    private var gearItem: [RideNumbers.Item] {
        ride.shownGear.map { [.init(label: "Gear", value: "\($0)", unit: "/ \(VirtualGears.count)")] } ?? []
    }

    @ViewBuilder private var overlay: some View {
        switch layout {
        case .simple:
            SimpleRideOverlay(ride: ride) { controls }
                .padding(Theme.Spacing.lg)
                .rideAnnouncements(ride)
                .rideEventOverlays(ride)
        case .advanced:
            advancedOverlay
        }
    }

    @ViewBuilder private var controls: some View {
        if showsControls || ride.phase == .ready || showsWorkouts {
            RideControls(ride: ride, showsWorkouts: $showsWorkouts, isFullScreen: isFullScreen)
                .transition(.opacity)
        }
    }

    private var advancedOverlay: some View {
        VStack(spacing: Theme.Spacing.md) {
            HStack(alignment: .top) {
                RideNumbers(items: [
                    .init(label: "Power", value: ride.displayPower.map { "\($0)" } ?? "–", unit: "W"),
                    .init(label: "Heart rate", value: ride.metrics.heartRate.map { "\(Int($0))" } ?? "–", unit: "bpm"),
                    .init(label: "Cadence", value: ride.metrics.cadence.map { "\(Int($0))" } ?? "–", unit: "rpm"),
                    .init(label: "Speed", value: String(format: "%.1f", ride.speed * 3.6), unit: "km/h")
                ] + gearItem)
                Spacer()
                // The group beside the numbers, so the road ahead stays clear.
                if !ride.standings.isEmpty {
                    RiderListCard(standings: ride.standings, draft: ride.draft, draftWatts: ride.draftWatts, partner: ride.partner)
                }
                RideNumbers(items: [
                    .init(label: "Distance", value: String(format: "%.1f", ride.ridden / 1000), unit: "km"),
                    .init(label: "Climbed", value: "\(Int(ride.climbed))", unit: "m"),
                    .init(label: "Time", value: Format.clock(ride.recorder.seconds), unit: ""),
                    .init(label: "Grade", value: String(format: "%.1f", ride.grade * 100), unit: "%")
                ])
            }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    RideGraphPanel(streams: ride.streamsSoFar)
                    SurfaceAnnouncer { ride.stretch }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: Theme.Spacing.sm) {
                    RideEventSide(ride: ride)
                    RideSegmentCards(ride: ride)
                    RideMinimapCard(ride: ride)
                }
            }
            Spacer()
            if let junction = ride.junctionAhead {
                JunctionCard(name: junction.name, metres: junction.metres, turn: ride.nextTurn ?? .straight) { ride.setTurn($0) }
            }
            RideWorkoutSection(ride: ride)
            RideProfileCard(ride: ride)
            controls
        }
        .padding(Theme.Spacing.lg)
        .rideAnnouncements(ride)
        .rideEventOverlays(ride)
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
