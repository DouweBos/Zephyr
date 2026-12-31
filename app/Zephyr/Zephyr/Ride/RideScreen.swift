// Ride/RideScreen.swift
// Zephyr
//
// Riding Zephyr Ride: the world fills the window, the HUD floats over it in light frost, keys and the iPhone drive it.

import SwiftUI
import ZephyrKit

struct RideScreen: View {
    @Environment(AppSession.self) private var app
    let ride: ZephyrRideSession
    @State private var showsControls = true
    @State private var lastActivity = Date.now
    @State private var isFullScreen = false
    @State private var showsWorkouts = false
    @AppStorage(ZephyrPreferences.Key.rideHUDLayout) private var layout = RideHUDLayout.standard
    @FocusState private var focused: Bool
    /// Zephyr World draws the ride; without it, once it's gone, or when the rider chose it, the flat ride view does.
    @State private var showsWorld = RideScreen.opensWorld(available: RideScreen.worldAvailable,
                                                          prefersFlat: ZephyrPreferences.ridesFlat())

    var body: some View {
        ZStack {
            if showsWorld { world } else { Theme.background.ignoresSafeArea() }
            if ride.phase == .finished {
                RideSummaryCard(ride: ride, planChanges: app.lastRideChanges, records: app.lastRideRecords,
                                progress: app.lastRideProgress, upload: app.lastRideUpload,
                                judged: app.judgedActivity(of: ride), save: app.rideSave, report: app.lastRideReport,
                                onSave: { app.saveRide() }, onDiscard: { app.discardRide() }) { app.closeZephyrRide() }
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
        .rideSoundNote(ride.conditions)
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
        .onKeyPress("t") { ride.thumbBack(); return .handled }
        .onKeyPress("v") { layout = layout.toggled; return .handled }
        .onKeyPress("m") { app.perform(.toggleRideSound); return .handled }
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
        .background(RideWindowReader())
        .onDisappear { RideWindow.rideEnded() }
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
    static var worldAvailable: Bool { RustWorld.isAvailable }
    #else
    static let worldAvailable = false
    #endif

    /// A ride opens in Zephyr World only when it's there and the rider hasn't chosen the flat view.
    static func opensWorld(available: Bool, prefersFlat: Bool) -> Bool { available && !prefersFlat }

    @ViewBuilder private var world: some View {
        #if os(macOS)
        ZephyrWorldView(ride: ride, look: app.training.profile.riderLook, islands: app.importedRoutes.islandFiles,
                        title: ride.title, onLoad: { ride.worldLoading($0) }, onGone: worldWent)
            .ignoresSafeArea()
        #endif
    }

    /// Zephyr World quit, never connected or stalled: the flat view takes over and a ride waiting for it can start.
    private func worldWent() {
        ride.worldLoading(.ready)
        showsWorld = false
    }

    /// Riding free the arrows pick the next turn (the card beside the chosen one); otherwise they change the camera.
    private func turnOrCycle(_ turn: Turn) -> KeyPress.Result {
        if ride.isWatching {
            ride.watchStep(ahead: turn == .left)
        } else if ride.freeRide != nil {
            ride.stepTurn(left: turn == .left)
        } else {
            ride.cycleCamera()
        }
        return .handled
    }

    private var overlay: some View {
        RideWorldHUD(ride: ride, layout: layout) { controls }
    }

    @ViewBuilder private var controls: some View {
        if showsControls || ride.phase == .ready || showsWorkouts {
            RideControls(ride: ride, showsWorkouts: $showsWorkouts, isFullScreen: isFullScreen)
                .transition(.opacity)
        }
    }
}

#Preview("Zephyr Ride, riding") {
    let app = AppSession.preview()
    app.startZephyrRide(route: EngineRoutes.all[7])
    return ZephyrRideView()
        .environment(app)
        .frame(width: 1100, height: 680)
}
