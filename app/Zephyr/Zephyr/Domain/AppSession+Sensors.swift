// Domain/AppSession+Sensors.swift
// Zephyr
//
// On a Mac shared by several riders the trainer is the Mac's, but a heart-rate strap, power meter and cadence sensor
// are the rider's: each rider's come back when they ride, unless they choose to use whatever is connected.

import Foundation
import ZephyrKit

extension AppSession {
    static let sensorsKey = "ZephyrRiderSensors"
    static let sharesSensorsKey = "ZephyrSharesSensors"

    /// The connected devices that belong to a rider rather than the Mac.
    var personalSensors: [TrainerDevice] { trainer.connectedDevices.filter { $0.kind != .trainer } }

    /// The sensors this rider had connected when they last handed the Mac over.
    var savedSensors: [TrainerDevice] {
        preferences.data(forKey: Self.sensorsKey).flatMap { try? JSONDecoder().decode([TrainerDevice].self, from: $0) } ?? []
    }

    /// Ride with any sensors already connected instead of only your own.
    var sharesSensors: Bool { preferences.bool(forKey: Self.sharesSensorsKey) }

    func setSharesSensors(_ on: Bool) {
        preferences.set(on, forKey: Self.sharesSensorsKey)
    }

    func keepSensors() {
        guard let data = try? JSONEncoder().encode(personalSensors) else { return }
        preferences.set(data, forKey: Self.sensorsKey)
    }

    /// Taking the Mac over from `previous`: their sensors go (unless this rider uses any), this rider's come back.
    /// `keep` is false when `previous` signed out, whose settings are already gone.
    func takeOverSensors(from previous: AppSession, keep: Bool = true) {
        if keep { previous.keepSensors() }
        let mine = savedSensors
        if !sharesSensors {
            for device in previous.personalSensors where !mine.contains(where: { $0.id == device.id }) { trainer.disconnect(device) }
        }
        let missing = mine.filter { saved in !trainer.connectedDevices.contains { $0.id == saved.id } }
        if !missing.isEmpty { trainer.reconnect(missing) }
    }
}
