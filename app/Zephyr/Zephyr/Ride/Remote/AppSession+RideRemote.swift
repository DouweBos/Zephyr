// Ride/Remote/AppSession+RideRemote.swift
// Zephyr
//
// The iPhone remote's two ends: the Mac hosts while Zephyr Ride is on screen, the phone looks for it while in the foreground.

import Foundation
import ZephyrKit

extension AppSession {
    func hostRideRemote() {
        rideRemoteHost.status = { [weak self] in self?.rideRemoteMessage ?? .idle }
        rideRemoteHost.perform = { [weak self] command in self?.zephyrRide?.perform(command) }
        rideRemoteHost.start()
    }

    var rideRemoteMessage: RideRemoteMessage {
        zephyrRide.map { .status($0.remoteStatus) } ?? .idle
    }

    func stopHostingRideRemote() {
        rideRemoteHost.stop()
    }

    func findRideRemote() {
        rideRemoteClient.start()
    }

    func stopFindingRideRemote() {
        rideRemoteClient.stop()
    }

    func openRideRemote() {
        showsRideRemote = true
    }

    func closeRideRemote() {
        showsRideRemote = false
    }

    func sendRideRemote(_ command: RideRemoteCommand) {
        rideRemoteClient.send(command)
    }
}
