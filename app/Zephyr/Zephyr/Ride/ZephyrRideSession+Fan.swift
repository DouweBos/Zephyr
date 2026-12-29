// Ride/ZephyrRideSession+Fan.swift
// Zephyr
//
// The smart fan in a ride: the ride's virtual speed or the rider's heart rate, once a ride second, low on a pause and
// off at the end (`release()`).

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    func driveFan() {
        guard phase == .riding else { return }
        fan?.ride(speedKph: speed * 3.6, heartRate: metrics.heartRate, thresholdHeartRate: profile.thresholdHeartRate,
                  paused: isPaused, at: TimeInterval(recorder.seconds))
    }
}
