// Components/RideSoundButton.swift
// Zephyr
//
// The ride's mute in one click, beside the conditions menu, and the short note muting shows over the ride.

import SwiftUI
import ZephyrKit

struct RideSoundButton: View {
    @Environment(AppSession.self) private var app
    let conditions: RideConditions

    var body: some View {
        GlassIconButton(symbol: conditions.sound.symbol, label: conditions.isMuted ? "Unmute sound" : "Mute sound") {
            app.perform(.toggleRideSound)
        }
        .accessibilityValue(conditions.sound.title)
        .help(conditions.isMuted ? "Unmute sound (M)" : "Mute sound (M)")
    }
}

extension SoundMode {
    /// A speaker: waves for everything, one wave for chimes only, slashed when off.
    var symbol: String {
        switch self {
        case .on: "speaker.wave.2"
        case .chimesOnly: "speaker.wave.1"
        case .off: "speaker.slash"
        }
    }
}

extension View {
    /// "Sound off" or "Sound on" for a moment after muting or unmuting, over the ride.
    func rideSoundNote(_ conditions: RideConditions) -> some View {
        overlay(alignment: .top) {
            if let note = conditions.soundNote {
                GlassToast(symbol: conditions.sound.symbol, message: note)
                    .fixedSize()
                    .padding(.top, 72)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: conditions.soundNote)
    }
}

#Preview("Ride sound button") {
    let app = AppSession.preview()
    let on = RideConditions(defaults: UserDefaults(suiteName: "preview.sound.on") ?? .standard)
    on.setSound(.on)
    let chimes = RideConditions(defaults: UserDefaults(suiteName: "preview.sound.chimes") ?? .standard)
    chimes.setSound(.chimesOnly)
    let off = RideConditions(defaults: UserDefaults(suiteName: "preview.sound.off") ?? .standard)
    off.setSound(.on)
    off.toggleMute()
    return HStack(spacing: Theme.Spacing.md) {
        RideSoundButton(conditions: on)
        RideSoundButton(conditions: chimes)
        RideSoundButton(conditions: off)
    }
    .padding(60)
    .rideSoundNote(off)
    .environment(app)
    .background(Theme.World.cover)
}
