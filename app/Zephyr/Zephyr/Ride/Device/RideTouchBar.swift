// Ride/Device/RideTouchBar.swift
// Zephyr
//
// The ride's controls for a finger on a bike: big buttons for pause, lap, skip, shift or the target, ERG/SIM and More,
// on an iPad on a stand or an iPhone in a holder. They do what the Mac's keys do.

import SwiftUI
import ZephyrKit

struct RideTouchBar: View {
    @Environment(AppSession.self) private var app
    let ride: ZephyrRideSession
    @Binding var showsWorkouts: Bool
    /// Numbers only: the world off for battery and heat, kept for the next ride.
    @Binding var numbersOnly: Bool
    var showsWorld = true
    @State private var confirmsEnd = false

    /// Big enough to hit with a gloved finger mid-interval.
    static let buttonSize: CGFloat = 64

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            if ride.phase == .ready, !ride.isInPen {
                Button { ride.start() } label: {
                    Label(ride.isTrainerConnected ? "Start riding" : "Start without a trainer", systemImage: "play.fill")
                        .font(.title3.weight(.semibold))
                        .frame(minHeight: Self.buttonSize - 16)
                        .padding(.horizontal, Theme.Spacing.md)
                }
                .buttonStyle(.borderedProminent)
                TouchBarButton(symbol: "xmark", label: "Close") { app.closeZephyrRide() }
            } else {
                riding
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .frame(maxWidth: .infinity)
        .confirmationDialog("End this ride?", isPresented: $confirmsEnd) {
            Button("End and save") { ride.finish() }
            Button("Keep riding", role: .cancel) {}
        }
    }

    /// Every button in a row where it fits; at a phone's width Lap and ERG/SIM move into More, keeping the rest 64 pt.
    private var riding: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.md) { buttons(compact: false) }
            HStack(spacing: Theme.Spacing.sm) { buttons(compact: true) }
        }
    }

    @ViewBuilder private func buttons(compact: Bool) -> some View {
        ForEach(RideTouchAction.shown(for: ride, compact: compact), id: \.self) { action in
            TouchBarButton(symbol: action.symbol(ride), label: action.label(ride), isOn: action.isOn(ride)) { action.perform(on: ride) }
            if action == .shiftDown, let gear = ride.shownGear {
                Text("\(gear)").font(.metricLarge).monospacedDigit().foregroundStyle(Theme.textPrimary)
                    .accessibilityLabel("Gear \(gear)")
            }
        }
        more(compact: compact)
    }

    private func more(compact: Bool) -> some View {
        Menu {
            if compact {
                Button { ride.markLap() } label: { Label("Lap", systemImage: "flag") }
                if ride.player != nil {
                    Button { ride.toggleErg() } label: {
                        Label(ride.isErg ? "Ride the road (SIM)" : "Hold the target (ERG)", systemImage: ride.isErg ? "lock.open" : "lock.fill")
                    }
                }
                Divider()
            }
            Button { showsWorkouts.toggle() } label: {
                Label(ride.isRidingWorkout ? "Workout or free ride" : "Start a workout", systemImage: "list.bullet.rectangle")
            }
            if showsWorld {
                Menu("Camera") {
                    ForEach(RideCamera.allCases, id: \.self) { camera in
                        Button { ride.setCamera(camera) } label: { Label(camera.title, systemImage: camera.symbol) }
                    }
                }
                Button { ride.snapPhoto() } label: { Label("Take a photo", systemImage: "camera.aperture") }
            }
            Toggle(isOn: $numbersOnly) { Label("Numbers only", systemImage: "number") }
            Button { app.perform(.toggleRideSound) } label: {
                Label(ride.conditions.isMuted ? "Unmute sound" : "Mute sound",
                      systemImage: ride.conditions.isMuted ? "speaker.wave.2" : "speaker.slash")
            }
            Divider()
            Button(role: .destructive) {
                if ride.endNeedsConfirmation { confirmsEnd = true } else { ride.finish() }
            } label: {
                Label("End ride", systemImage: "flag.checkered")
            }
        } label: {
            TouchBarIcon(symbol: "ellipsis", isOn: false)
        }
        .accessibilityLabel("More")
    }
}

/// The touch bar's buttons, each doing what the Mac's key for it does.
enum RideTouchAction: Hashable, CaseIterable {
    case pause, lap, skip, shiftDown, shiftUp, lowerTarget, raiseTarget, erg

    /// In order; compact leaves Lap and ERG/SIM to More. Shifting takes the place of the target's 5% steps.
    @MainActor static func shown(for ride: ZephyrRideSession, compact: Bool) -> [RideTouchAction] {
        let workout = ride.player != nil
        var actions: [RideTouchAction] = [.pause]
        if !compact { actions.append(.lap) }
        if workout { actions.append(.skip) }
        if ride.canShift { actions += [.shiftDown, .shiftUp] } else if workout { actions += [.lowerTarget, .raiseTarget] }
        if workout, !compact { actions.append(.erg) }
        return actions
    }

    @MainActor func symbol(_ ride: ZephyrRideSession) -> String {
        switch self {
        case .pause: ride.isPaused ? "play.fill" : "pause.fill"
        case .lap: "flag"
        case .skip: "forward.end.fill"
        case .shiftDown, .lowerTarget: "minus"
        case .shiftUp, .raiseTarget: "plus"
        case .erg: ride.isErg ? "lock.fill" : "lock.open"
        }
    }

    @MainActor func label(_ ride: ZephyrRideSession) -> String {
        switch self {
        case .pause: ride.isPaused ? "Resume" : "Pause"
        case .lap: "Lap"
        case .skip: "Skip interval"
        case .shiftDown: "Shift down"
        case .shiftUp: "Shift up"
        case .lowerTarget: "Lower the target 5%"
        case .raiseTarget: "Raise the target 5%"
        case .erg: ride.isErg ? "Ride the road" : "Hold the target"
        }
    }

    @MainActor func isOn(_ ride: ZephyrRideSession) -> Bool {
        switch self {
        case .pause: ride.isPaused
        case .erg: ride.isErg
        default: false
        }
    }

    @MainActor func perform(on ride: ZephyrRideSession) {
        switch self {
        case .pause: ride.togglePause()
        case .lap: ride.markLap()
        case .skip: ride.skipInterval()
        case .shiftDown: ride.shift(up: false)
        case .shiftUp: ride.shift(up: true)
        case .lowerTarget: ride.adjustIntensity(up: false)
        case .raiseTarget: ride.adjustIntensity(up: true)
        case .erg: ride.toggleErg()
        }
    }
}

/// One of the touch bar's buttons: a big glass circle.
struct TouchBarButton: View {
    let symbol: String
    let label: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.play(.tap)
            action()
        } label: {
            TouchBarIcon(symbol: symbol, isOn: isOn)
        }
        .buttonStyle(.plain)
        .pointerHover(.highlight)
        .accessibilityLabel(label)
    }
}

struct TouchBarIcon: View {
    let symbol: String
    let isOn: Bool

    var body: some View {
        GlassIcon(symbol: symbol, tint: nil, isOn: isOn, size: RideTouchBar.buttonSize)
    }
}

#Preview("Ride touch bar") {
    let app = AppSession.preview()
    app.startZephyrRide(route: EngineRoutes.all[7])
    if let template = WorkoutLibrary.templates(in: .threshold).first { app.startWorkoutInRide(template) }
    app.zephyrRide?.start()
    return RideTouchBar(ride: app.zephyrRide!, showsWorkouts: .constant(false), numbersOnly: .constant(false))
        .environment(app)
        .padding()
        .frame(width: 820)
        .background(Theme.World.sky)
}
