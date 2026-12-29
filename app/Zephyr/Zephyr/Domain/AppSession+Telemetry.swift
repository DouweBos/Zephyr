// Domain/AppSession+Telemetry.swift
// Zephyr
//
// Anonymous usage data: the rider's consent, rides started and ended, and errors from the stores.

import Foundation
import ZephyrKit

extension AppSession {
    var sharesUsageData: Bool { telemetry.mode == .full }

    /// Settings' and onboarding's choice; off still sends the one launch heartbeat, as Argus does.
    func setSharesUsageData(_ shares: Bool) {
        telemetry.setMode(shares ? .full : .presence)
    }

    /// Onboarding asks once per install, whichever rider gets there first.
    var asksUsageConsent: Bool { !telemetry.hasAnsweredConsent }

    /// The stores' failures, scrubbed in ZephyrKit; the message a rider saw, never what they typed.
    func wireTelemetryErrors() {
        account.onError = { [weak self] error, source in self?.reportError(error, source: source) }
        connections.onError = { [weak self] error in self?.reportError(error, source: "connections") }
    }

    /// Typed by domain and code (`NSURLErrorDomain -1009`, `ZephyrKit.APIError 2`): Foundation's errors all box as NSError.
    func reportError(_ error: any Error, source: String) {
        let bridged = error as NSError
        telemetry.captureError(type: "\(bridged.domain) \(bridged.code)", message: error.localizedDescription, source: source)
    }

    func rideStarted(kind: TelemetryEvent.RideKind, planned: Bool) {
        telemetry.capture(.rideStarted(kind: kind, planned: planned))
    }

    /// A saved ride is counted when it's saved; one closed unsaved, when it closes. A ride never started isn't a ride.
    func rideEnded(kind: TelemetryEvent.RideKind, saved: Bool, seconds: Int) {
        telemetry.capture(.rideEnded(kind: kind, saved: saved, minutes: seconds / 60))
    }

    func rideClosedUnsaved(_ ride: ZephyrRideSession) {
        guard ride.phase != .ready, ride.savedActivity == nil else { return }
        rideEnded(kind: ride.telemetryKind, saved: false, seconds: ride.recorder.seconds)
    }

    func rideClosedUnsaved(_ ride: RideViewModel) {
        guard ride.phase != .ready, ride.savedActivity == nil else { return }
        rideEnded(kind: .indoor, saved: false, seconds: ride.recorder.seconds)
    }

    /// Which ride a saved activity came from, for `ride_ended`.
    func telemetryKind(of activity: Activity) -> TelemetryEvent.RideKind {
        if let zephyrRide, zephyrRide.savedActivity?.id == activity.id { return zephyrRide.telemetryKind }
        return .indoor
    }
}

extension ZephyrRideSession {
    var telemetryKind: TelemetryEvent.RideKind {
        if event != nil { return .event }
        if workoutPart != nil { return .workout }
        return freeRide != nil ? .freeRide : .route
    }

    var isPlanned: Bool { plannedSession != nil || eventSession != nil }
}
