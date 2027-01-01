// Ride/RideKeys.swift
// Zephyr
//
// The ride screen's keys, on the Mac and an iPad's keyboard alike, its sound, and on the Mac its window going full screen.

import SwiftUI
import ZephyrKit

struct RideKeys: ViewModifier {
    @Environment(AppSession.self) private var app
    let ride: ZephyrRideSession
    let showsWorld: Bool
    @Binding var showsWorkouts: Bool
    @Binding var layout: RideHUDLayout
    @Binding var isFullScreen: Bool
    var focused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused(focused)
            .focusEffectDisabled()
            .onAppear { focused.wrappedValue = true }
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
            .onKeyPress(.escape) { escape() }
            .onChange(of: ride.metrics.cadence) { ride.noticePedalling() }
            .onChange(of: ride.metrics.power) { ride.noticePedalling() }
            #if os(macOS)
            .background(RideWindowReader())
            .onDisappear { RideWindow.rideEnded() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in isFullScreen = true }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in isFullScreen = false }
            .toolbar(.hidden, for: .windowToolbar)
            #endif
    }

    private func escape() -> KeyPress.Result {
        if ride.isCleanView {
            ride.setCleanView(false)
            return .handled
        }
        if ride.isWatching {
            ride.stopWatching()
            return .handled
        }
        #if os(macOS)
        guard RideWindow.isFullScreen else { return .ignored }
        RideWindow.toggle()
        return .handled
        #else
        return .ignored
        #endif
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
}
