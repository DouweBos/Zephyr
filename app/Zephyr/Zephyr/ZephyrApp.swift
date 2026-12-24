// ZephyrApp.swift
// Zephyr
//
// Application entry point.

import SwiftUI
import ZephyrKit

@main
struct ZephyrApp: App {
    var body: some Scene {
        WindowGroup("Zephyr") {
            Text("Zephyr: \(WorkoutLibrary.all.count) sessions")
                .padding()
                .background(Theme.background)
        }
    }
}
