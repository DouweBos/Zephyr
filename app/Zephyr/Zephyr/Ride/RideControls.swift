// Ride/RideControls.swift
// Zephyr
//
// The ride's floating controls: start, pause, the workout's target and ERG, switching between a workout and free
// riding, the camera, names, trainer feel, the fan, sound, conditions, full screen and end.

import SwiftUI
import ZephyrKit

struct RideControls: View {
    @Environment(AppSession.self) private var app
    let ride: ZephyrRideSession
    @Binding var showsWorkouts: Bool
    let isFullScreen: Bool
    /// Over the world; the flat ride view has no camera or names over riders to change.
    var overWorld = true
    @AppStorage(ZephyrPreferences.Key.showsNameTags) private var showsNameTags = true
    @AppStorage(ZephyrPreferences.Key.rideHUDLayout) private var layout = RideHUDLayout.standard
    @State private var barHeight: CGFloat = 60
    @State private var confirmsEnd = false

    var body: some View {
        // Floats above the bar over the profile rather than taking a share of the HUD's column, which squeezed its
        // list away to nothing.
        bar.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            .overlay(alignment: .bottom) {
                if showsWorkouts, ride.phase != .finished {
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
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, barHeight + Theme.Spacing.md)
                }
            }
    }

    private var bar: some View {
        HStack(spacing: Theme.Spacing.md) {
            if ride.phase == .ready, !ride.isInPen {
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
                GlassIconButton(symbol: ride.isRidingWorkout ? "road.lanes" : "list.bullet.rectangle",
                                label: ride.isRidingWorkout ? "Workout or free ride" : "Start a workout", isOn: showsWorkouts) {
                    showsWorkouts.toggle()
                }
                if ride.canChangePartner {
                    RidePartnerMenu(partners: ride.partnersOnOffer, current: ride.partner) { ride.changePartner(to: $0) }
                }
                if ride.player != nil {
                    GlassIconButton(symbol: "minus", label: "Lower the target 5%") { ride.adjustIntensity(up: false) }
                    GlassIconButton(symbol: "plus", label: "Raise the target 5%") { ride.adjustIntensity(up: true) }
                    GlassIconButton(symbol: ride.isErg ? "lock.fill" : "lock.open", label: ride.isErg ? "Ride the road" : "Hold the target",
                                    isOn: ride.isErg) { ride.toggleErg() }
                    GlassIconButton(symbol: "forward.end.fill", label: "Skip interval") { ride.skipInterval() }
                    GlassIconButton(symbol: "goforward.60", label: "Hold this interval a minute longer") { ride.extendInterval() }
                }
                if overWorld {
                    GlassIconButton(symbol: ride.camera.symbol, label: "Camera: \(ride.camera.title). Change camera") { ride.cycleCamera() }
                        .contextMenu {
                            ForEach(RideCamera.allCases, id: \.self) { camera in
                                Button { ride.setCamera(camera) } label: {
                                    Label("\(camera.title) (\(String(camera.key)))", systemImage: camera.symbol)
                                }
                            }
                        }
                    GlassIconButton(symbol: "camera.aperture", label: "Take a photo for the ride's gallery") { ride.snapPhoto() }
                    GlassIconButton(symbol: "person.text.rectangle", label: showsNameTags ? "Hide names" : "Show names",
                                    isOn: showsNameTags) { showsNameTags.toggle() }
                }
                GlassIconButton(symbol: layout == .simple ? "rectangle.grid.2x2" : "rectangle",
                                label: layout == .simple ? "Advanced layout" : "Simple layout") { layout = layout.toggled }
                if let gear = ride.shownGear { GearShifter(gear: gear) { ride.shift(up: $0) } }
                TrainerFeelMenu(ride: ride)
                if let fan = ride.fan, fan.isConnected { RideFanMenu(fan: fan) }
                RideSoundButton(conditions: ride.conditions)
                RideConditionsMenu(conditions: ride.conditions)
                #if os(macOS)
                GlassIconButton(symbol: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                label: isFullScreen ? "Leave full screen" : "Full screen") { RideWindow.toggle() }
                #endif
                GlassIconButton(symbol: "flag.checkered", label: "End ride", tint: Theme.danger) {
                    if ride.endNeedsConfirmation { confirmsEnd = true } else { ride.finish() }
                }
                .confirmationDialog("End this ride?", isPresented: $confirmsEnd) {
                    Button("End and save") { ride.finish() }
                    Button("Keep riding", role: .cancel) {}
                } message: {
                    Text("\(Format.clock(ride.recorder.seconds)) and \(Format.km(ride.ridden)) are saved and the summary opens.")
                }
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

#Preview("Ride controls") {
    let app = AppSession.preview()
    app.startZephyrRide(route: AppSession.freeRideStart.route)
    return RideControls(ride: app.zephyrRide!, showsWorkouts: .constant(true), isFullScreen: false)
        .environment(app)
        .padding()
        .background(Theme.World.sky)
}
