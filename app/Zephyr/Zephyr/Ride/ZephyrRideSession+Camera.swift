// Ride/ZephyrRideSession+Camera.swift
// Zephyr
//
// The ride's camera in Zephyr World: C, the number keys, the controls, the companion and a shifter's button change it.
// And the clean view, H hiding every panel over the world and H or Esc bringing them back.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    func cycleCamera() {
        setCamera(camera.next)
    }

    func setCamera(_ camera: RideCamera) {
        self.camera = camera
        UserDefaults.standard.set(camera.rawValue, forKey: ZephyrPreferences.Key.rideCamera)
    }

    func toggleCleanView() {
        setCleanView(!isCleanView)
    }

    func setCleanView(_ on: Bool) {
        guard on != isCleanView, !on || phase != .finished else { return }
        isCleanView = on
        cleanViewSince = on ? .now : nil
    }
}
