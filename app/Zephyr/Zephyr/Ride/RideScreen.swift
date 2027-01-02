// Ride/RideScreen.swift
// Zephyr
//
// Riding Zephyr Ride: the world fills the window, the HUD floats over it in light frost, keys and the iPhone drive it.
// On an iPad or iPhone the device's layout places the world, the numbers and the touch bar (RideDeviceLayout).

import SwiftUI
import ZephyrKit

struct RideScreen: View {
    @Environment(AppSession.self) private var app
    let ride: ZephyrRideSession
    @State private var showsControls = true
    @State private var lastActivity = Date.now
    @State private var isFullScreen = false
    @State private var showsWorkouts = false
    @AppStorage(ZephyrPreferences.Key.rideHUDLayout) private var hudLayout = RideHUDLayout.standard
    @FocusState private var focused: Bool
    /// Zephyr World draws the ride; without it, once it's gone, or when the rider chose it, the flat ride view does.
    @State private var showsWorld = RideScreen.opensWorld(available: RideScreen.worldAvailable,
                                                          prefersFlat: ZephyrPreferences.ridesFlat())
    @State private var monitor = RideDeviceMonitor()
    @AppStorage(ZephyrPreferences.Key.rideFrameRate, store: .standard) private var frameRateSetting = RideFrameRate.auto
    private let device = RideDeviceKind.current

    var body: some View {
        GeometryReader { proxy in
            let layout = RideDeviceLayout.resolve(device: device, size: proxy.size)
            let frames = layout.frames(in: proxy.size, showsWorld: showsWorld)
            ZStack(alignment: .topLeading) {
                Theme.background.ignoresSafeArea()
                if showsWorld, let rect = frames.world {
                    world(fills: layout.floatsHUD).frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                }
                if showsPanels(layout) { panels(layout, frames: frames) }
                if showsPanels(layout), let rect = Self.announcementsFrame(frames, showsWorld: showsWorld) {
                    Color.clear.rideAnnouncements(ride).frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                }
                state(layout).frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .overlay(alignment: .top) {
            if device != .mac { RideDeviceBanners(monitor: monitor) { setNumbersOnly(true) }.padding(.top, Theme.Spacing.sm) }
        }
        .onAppear { if !showsWorld { ride.worldLoading(.ready) } }
        .keepsScreenAwake(ride.phase != .finished)
        #if os(iOS)
        .persistentSystemOverlays(.hidden)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        #endif
        .onAppear { if device != .mac { monitor.start() } }
        .onDisappear { monitor.stop() }
        .sheet(isPresented: Binding(get: { showsWorkouts && device != .mac }, set: { showsWorkouts = $0 })) { workoutPicker }
        .modifier(RideKeys(ride: ride, showsWorld: showsWorld, showsWorkouts: $showsWorkouts, layout: $hudLayout,
                           isFullScreen: $isFullScreen, focused: $focused))
        .onContinuousHover { _ in
            lastActivity = .now
            withAnimation { showsControls = true }
        }
        .task {
            // Controls fade after 3 s without the pointer moving, so the road has the screen; the touch bar stays.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Date.now.timeIntervalSince(lastActivity) > 3, ride.phase == .riding { withAnimation { showsControls = false } }
                #if os(iOS)
                app.showOwnRideActivity()
                #endif
            }
        }
    }

    /// What shows over the world and panels for the ride's state.
    @ViewBuilder private func state(_ layout: RideDeviceLayout) -> some View {
        if ride.phase == .finished {
            RideSummaryCard(ride: ride, planChanges: app.lastRideChanges, records: app.lastRideRecords,
                            progress: app.lastRideProgress, upload: app.lastRideUpload,
                            judged: app.judgedActivity(of: ride), save: app.rideSave, report: app.lastRideReport,
                            onSave: { app.saveRide() }, onDiscard: { app.discardRide() }) { app.closeZephyrRide() }
        } else if ride.isWatching, !ride.isCleanView {
            RaceWatchOverlay(ride: ride).padding(Theme.Spacing.lg)
        } else if !showsWorld, device == .mac {
            FlatRideView(ride: ride, showsWorkouts: $showsWorkouts, isFullScreen: isFullScreen, layout: hudLayout)
        } else if showsWorld, !ride.isWorldReady {
            LoadingWorldCard(load: ride.world, title: ride.title, startsWhenReady: ride.startsWhenReady,
                             penSeconds: ride.penSeconds, start: { ride.start() }, close: { app.closeZephyrRide() })
        } else if ride.isCleanView, layout.floatsHUD {
            CleanViewHint(since: ride.cleanViewSince)
        } else if layout.floatsHUD, showsWorld {
            overlay(layout)
        }
    }

    /// Where a panels layout shows the ride's announcements: over the world, or over the numbers without one.
    static func announcementsFrame(_ frames: RideFrames, showsWorld: Bool) -> CGRect? {
        showsWorld ? frames.world : frames.panel
    }

    /// The numbers and touch bar beside or under the world on a device, once there's a ride to show in them.
    private func showsPanels(_ layout: RideDeviceLayout) -> Bool {
        layout != .mac && !(layout.floatsHUD && showsWorld) && ride.phase != .finished && !ride.isWatching
            && (!showsWorld || ride.isWorldReady)
    }

    @ViewBuilder private func panels(_ layout: RideDeviceLayout, frames: RideFrames) -> some View {
        if let rect = frames.panel {
            RideDevicePanel(ride: ride, layout: layout, showsWorld: showsWorld, width: rect.width)
                .frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
        }
        if let rect = frames.bar {
            touchBar.frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
        }
    }

    private var touchBar: some View {
        RideTouchBar(ride: ride, showsWorkouts: $showsWorkouts,
                     numbersOnly: Binding(get: { !showsWorld }, set: { setNumbersOnly($0) }), showsWorld: showsWorld)
    }

    private var workoutPicker: some View {
        RideWorkoutPicker(today: app.todaysRideToStart, isRidingWorkout: ride.isRidingWorkout,
                          start: { template, session in
                              app.startWorkoutInRide(template, session: session)
                              showsWorkouts = false
                          },
                          dropToFreeRide: {
                              ride.dropWorkout()
                              showsWorkouts = false
                          },
                          close: { showsWorkouts = false })
            .presentationDetents([.medium, .large])
    }

    /// Numbers only turns the world off (or back on) now and for the next ride, as Settings' flat ride view does.
    private func setNumbersOnly(_ on: Bool) {
        ZephyrPreferences.setRidesFlat(on)
        guard RideScreen.worldAvailable || on else { return }
        showsWorld = !on
        if on { ride.worldLoading(.ready) }
    }

    static var worldAvailable: Bool { RustWorld.isAvailable }

    /// A ride opens in Zephyr World only when it's there and the rider hasn't chosen the flat view.
    static func opensWorld(available: Bool, prefersFlat: Bool) -> Bool { available && !prefersFlat }

    /// Over the whole screen (the Mac, an iPad on a stand) it runs under the safe areas; in a device's stack it keeps to its slot.
    private func world(fills: Bool) -> some View {
        ZephyrWorldView(ride: ride, look: app.training.profile.riderLook, islands: app.importedRoutes.islandFiles,
                        title: ride.title, quality: monitor.quality, frameRate: monitor.frameRate(frameRateSetting),
                        onFrame: { monitor.recordFrame(gap: $0, work: $1, now: $2, setting: frameRateSetting) },
                        onLoad: { ride.worldLoading($0) }, onGone: worldWent)
            .ignoresSafeArea(edges: fills ? .all : [])
    }

    /// Zephyr World quit, never connected or stalled: the flat view takes over and a ride waiting for it can start.
    private func worldWent() {
        ride.worldLoading(.ready)
        showsWorld = false
    }

    /// The HUD over the world; on a stand round the world's edges, with the touch bar for its controls.
    @ViewBuilder private func overlay(_ layout: RideDeviceLayout) -> some View {
        if layout == .stand {
            RideStandHUD(ride: ride) { touchBar }
        } else {
            RideWorldHUD(ride: ride, layout: hudLayout) { controls }
        }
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
