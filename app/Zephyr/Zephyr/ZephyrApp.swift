// ZephyrApp.swift
// Zephyr
//
// Application entry point: the riders signed in on this Mac and the session of the one riding, live or mock.

import SwiftUI
import ZephyrKit
#if os(macOS)
import AppKit
#endif

@main
struct ZephyrApp: App {
    @State private var riders: Riders
    @AppStorage(ZephyrPreferences.Key.appearance) private var appearance = "system"
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @State private var updater = AppUpdater()
    @State private var remote: EdgeRemote
    #endif

    init() {
        // The island and its routes take seconds to build: start now, off the main thread, before a screen asks for them.
        RouteWarmUp.shared.start()
        // The test host's own session waits for them too, so its window doesn't freeze; the tests' stores still compute at once.
        TrainingStore.waitsForRoutes = true
        let riders: Riders = LaunchOptions.isMock || LaunchOptions.isSandboxed ? .mock() : .live()
        TrainingStore.waitsForRoutes = !LaunchOptions.isSandboxed
        _riders = State(initialValue: riders)
        // The launch heartbeat; a mock or test-hosting Mac's client has nowhere to send it.
        riders.device.telemetry.start()
        RiderAvatar.prewarm()
        #if os(macOS)
        // Hosting tests: no Dock icon, no focus and no window, so tests holding the main thread never beachball on screen.
        if LaunchOptions.hostsTests { NSApplication.shared.setActivationPolicy(.prohibited) }
        _remote = State(initialValue: EdgeRemote { [weak riders] in riders?.session })
        WorldWarmUp.shared.startIfNeeded()
        // Painted while the Mac is idle at launch: once a ride's world is building, the cores are all taken.
        MinimapBackdrop.warm()
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        WindowGroup("Zephyr", id: "main") {
            main.environment(updater).environment(remote).frame(minWidth: 820, minHeight: 600).modifier(OpensSettingsAtLaunch())
        }
            .defaultSize(width: 1120, height: 780)
            .defaultLaunchBehavior(LaunchOptions.hostsTests ? .suppressed : .automatic)
            .commands { ZephyrCommands(riders: riders, updater: updater) }
        Settings {
            SettingsView()
                .environment(app)
                .environment(riders)
                .defaultAppStorage(app.preferences)
                .id(ObjectIdentifier(app))
                .environment(updater)
                .preferredColorScheme(colorScheme)
                .frame(width: 560, height: 620)
        }
        #else
        WindowGroup("Zephyr", id: "main") { main }
        #endif
    }

    private var app: AppSession { riders.session }

    private var main: some View {
        RidersRoot()
            .environment(riders)
            .preferredColorScheme(colorScheme)
            .onOpenURL { url in Task { await app.handleOpenURL(url) } }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { Task { await app.didBecomeActive() } }
                #if os(iOS)
                // Look for a Mac riding Zephyr Ride only while in the foreground; inactive (Control Center) keeps the link.
                if phase == .active { app.findRideRemote() } else if phase == .background { app.rideRemoteWentToBackground() }
                #endif
            }
            #if os(macOS)
            // Asleep, the Mac stops advertising the companion's link; awake again, the rider's phone finds it.
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
                app.macAwakeChanged(false)
            }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
                app.macAwakeChanged(true)
            }
            #endif
    }

    private var colorScheme: ColorScheme? {
        if let forced = LaunchOptions.appearance { return forced }
        return switch appearance {
        case "dark": .dark
        case "light": .light
        default: nil
        }
    }
}
