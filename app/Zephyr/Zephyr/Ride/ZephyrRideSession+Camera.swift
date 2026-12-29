// Ride/ZephyrRideSession+Camera.swift
// Zephyr
//
// The ride's camera in Zephyr World: C, the number keys, the controls, the companion and a shifter's button change it.
// And the clean view, H hiding every panel over the world and H or Esc bringing them back; the world's overlays go
// with it and under the summary.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    func cycleCamera() {
        // Watching another rider there's no rider's eye: theirs isn't yours to look through.
        setCamera(isWatching && camera.next == .firstPerson ? camera.next.next : camera.next)
    }

    func setCamera(_ camera: RideCamera) {
        guard !(isWatching && camera == .firstPerson) else { return }
        self.camera = camera
        UserDefaults.standard.set(camera.rawValue, forKey: ZephyrPreferences.Key.rideCamera)
    }

    /// Whether Zephyr World draws its overlays (the names over the riders): never in the clean view, nor under the
    /// summary, where a name would poke out above the card.
    var showsWorldOverlays: Bool { !isCleanView && phase != .finished }

    func toggleCleanView() {
        setCleanView(!isCleanView)
    }

    func setCleanView(_ on: Bool) {
        guard on != isCleanView, !on || phase != .finished else { return }
        isCleanView = on
        cleanViewSince = on ? .now : nil
    }
}
