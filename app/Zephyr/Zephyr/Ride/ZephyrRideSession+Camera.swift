// Ride/ZephyrRideSession+Camera.swift
// Zephyr
//
// The ride's camera in Zephyr World: C, the number keys, the controls, the companion and a shifter's button change it.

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
}
