// ZephyrApp.swift
// Zephyr
//
// Application entry point: one AppSession for the app's lifetime, live or mock.

import SwiftUI
import ZephyrKit

@main
struct ZephyrApp: App {
    @State private var app: AppSession
    @AppStorage(ZephyrPreferences.Key.appearance) private var appearance = "system"
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @State private var updater = AppUpdater()
    @State private var remote: EdgeRemote
    #endif

    init() {
        let app: AppSession = LaunchOptions.isMock || LaunchOptions.isSandboxed ? .mock(checkpoints: FileRideCheckpointStore.mock) : .live()
        _app = State(initialValue: app)
        RiderAvatar.prewarm()
        #if os(macOS)
        _remote = State(initialValue: EdgeRemote(app: app))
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
            .commands { ZephyrCommands(app: app, updater: updater) }
        Settings {
            SettingsView()
                .environment(app)
                .environment(updater)
                .preferredColorScheme(colorScheme)
                .frame(width: 560, height: 620)
        }
        #else
        WindowGroup("Zephyr", id: "main") { main }
        #endif
    }

    private var main: some View {
        RootView()
            .environment(app)
            .preferredColorScheme(colorScheme)
            .task { await app.start() }
            .onOpenURL { url in Task { await app.handleOpenURL(url) } }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { Task { await app.didBecomeActive() } }
                #if os(iOS)
                // Look for a Mac riding Zephyr Ride only while in the foreground; inactive (Control Center) keeps the link.
                if phase == .active { app.findRideRemote() } else if phase == .background { app.rideRemoteWentToBackground() }
                #endif
            }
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
