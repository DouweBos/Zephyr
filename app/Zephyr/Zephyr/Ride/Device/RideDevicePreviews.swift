// Ride/Device/RideDevicePreviews.swift
// Zephyr
//
// The iPad's ride layouts for the canvas, with sky in place of the world the engine draws.

import SwiftUI
import ZephyrKit

#Preview("Ride on iPad, stand") {
    let app = AppSession.preview()
    app.startZephyrRide(route: EngineRoutes.all[7])
    if let template = WorkoutLibrary.templates(in: .threshold).first { app.startWorkoutInRide(template) }
    app.zephyrRide?.start()
    return ZStack(alignment: .bottom) {
        Theme.World.sky
        RideTouchBar(ride: app.zephyrRide!, showsWorkouts: .constant(false), numbersOnly: .constant(false))
            .padding(.bottom, Theme.Spacing.lg)
    }
    .overlay(alignment: .top) { RideWorkoutSection(ride: app.zephyrRide!).scaleEffect(RideDeviceLayout.stand.hudScale).padding(.top, 60) }
    .environment(app)
    .frame(width: 1180, height: 820)
}

#Preview("Ride on iPad, portrait") {
    let app = AppSession.preview()
    app.startZephyrRide(route: EngineRoutes.all[7])
    if let template = WorkoutLibrary.templates(in: .threshold).first { app.startWorkoutInRide(template) }
    let size = CGSize(width: 820, height: 1180)
    let frames = RideDeviceLayout.padPortrait.frames(in: size, showsWorld: true)
    return VStack(spacing: 0) {
        Theme.World.sky.frame(height: frames.world?.height)
        RideDevicePanel(ride: app.zephyrRide!, layout: .padPortrait, showsWorld: true, width: size.width)
            .frame(height: frames.panel?.height)
        RideTouchBar(ride: app.zephyrRide!, showsWorkouts: .constant(false), numbersOnly: .constant(false))
            .frame(height: frames.bar?.height)
    }
    .environment(app)
    .frame(width: size.width, height: size.height)
    .background(Theme.background)
}
