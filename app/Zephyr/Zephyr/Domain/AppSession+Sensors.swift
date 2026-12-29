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

    /// The sensors this rider connected last, kept to connect again at launch and when they take the Mac back.
    var savedSensors: [TrainerDevice] {
        sensorMemory?.data(forKey: Self.sensorsKey).flatMap { try? JSONDecoder().decode([TrainerDevice].self, from: $0) } ?? []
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

    /// The mock without a rider keeps nothing: its settings would be the real app's.
    var sensorMemory: UserDefaults? { isMock && rider == nil ? nil : preferences }

    /// A sensor of the rider's connected: it's kept, in place of any of its kind, to connect again next launch. Disconnect
    /// forgets them all.
    func trainerDeviceChanged(_ change: TrainerDeviceChange) {
        guard let memory = sensorMemory else { return }
        switch change {
        case .connected(let device) where device.kind != .trainer:
            let kept = savedSensors.filter { $0.kind != device.kind } + [device]
            if let data = try? JSONEncoder().encode(kept) { memory.set(data, forKey: Self.sensorsKey) }
        case .connected:
            break
        case .forgotten:
            memory.removeObject(forKey: Self.sensorsKey)
        }
    }

    /// At launch: the Mac's trainer and this rider's own sensors connect again on their own once they're in range.
    func reconnectRememberedDevices() {
        trainer.reconnectRemembered()
        let missing = savedSensors.filter { saved in !trainer.connectedDevices.contains { $0.id == saved.id } }
        if !missing.isEmpty { trainer.reconnect(missing) }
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

    /// The trainer feel the next ride starts with, or the live ride's.
    var trainerFeel: TrainerFeel { zephyrRide?.feel ?? ZephyrPreferences.trainerFeel(in: preferences) }

    /// Road feel from the trainer card: on or off and its strength, kept for the rider's rides and felt at once in a live one.
    func setRoadFeel(_ on: Bool, strength: Double) {
        var feel = trainerFeel
        feel.roadFeel = on
        feel.roadFeelStrength = strength
        if let zephyrRide { zephyrRide.setFeel(feel) } else { ZephyrPreferences.save(feel, in: preferences) }
    }
}
