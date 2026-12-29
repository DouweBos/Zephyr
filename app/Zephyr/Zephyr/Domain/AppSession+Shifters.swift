// Domain/AppSession+Shifters.swift
// Zephyr
//
// A hardware shifter's button, as a ride command: to Zephyr Ride on this Mac, the indoor ride, or the Mac's ride through
// the iPhone companion.

import Foundation
import ZephyrKit

extension AppSession {
    func performShifter(_ action: ShifterAction) {
        if let zephyrRide {
            zephyrRide.perform(action.command)
        } else if let ride {
            switch action {
            case .skipInterval: ride.skipInterval()
            case .pause: ride.togglePause()
            case .shiftUp, .shiftDown, .lap, .camera: break
            }
        } else if rideRemoteClient.status != nil {
            rideRemoteClient.send(action.command)
        }
    }
}
