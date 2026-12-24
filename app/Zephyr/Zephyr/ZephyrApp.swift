// ZephyrApp.swift
// Zephyr
//
// Application entry point: one AppSession for the app's lifetime, live or mock.

import SwiftUI
import ZephyrKit

@main
struct ZephyrApp: App {
    @State private var app: AppSession = LaunchOptions.isMock || LaunchOptions.isSandboxed ? .mock() : .live()
    @AppStorage(ZephyrPreferences.Key.appearance) private var appearance = "system"
    #if os(macOS)
    @State private var updater = AppUpdater()
    #endif

    var body: some Scene {
        #if os(macOS)
        WindowGroup("Zephyr", id: "main") { main.environment(updater).frame(minWidth: 820, minHeight: 600) }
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
