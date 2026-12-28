// Ride/Remote/AppSession+RideRemote.swift
// Zephyr
//
// The iPhone remote's two ends: the Mac hosts while Zephyr Ride is on screen, the phone looks for it while in the foreground.

import Foundation
import ZephyrKit

extension AppSession {
    func hostRideRemote() {
        rideRemoteHost.status = { [weak self] in self?.rideRemoteMessage ?? .idle }
        rideRemoteHost.perform = { [weak self] command in self?.performRideRemote(command) }
        rideRemoteHost.start()
    }

    var rideRemoteMessage: RideRemoteMessage {
        guard let ride = zephyrRide else { return .idle }
        var status = ride.remoteStatus
        // Riding free, the phone can start today's planned ride from here, as the controls can.
        if !ride.isRidingWorkout, ride.phase != .finished { status.todaysWorkout = todaysRideToStart?.template.name }
        // The phone's toast for a level-up or a badge, once the ride is saved.
        if ride.phase == .finished, ride.savedActivity != nil { status.progress = lastRideProgress }
        return .status(status)
    }

    func performRideRemote(_ command: RideRemoteCommand) {
        if command == .startTodaysWorkout, let today = todaysRideToStart {
            startWorkoutInRide(today.template, session: today.session)
        } else {
            zephyrRide?.perform(command)
        }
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
