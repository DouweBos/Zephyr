// Domain/SmartFan.swift
// Zephyr
//
// A smart fan beside the trainer (Wahoo's KICKR Headwind): found, connected and set to a percent; what it follows in a
// ride is the ride engine's (`FanDirector`), kept per rider by `FanStore` (BluetoothFan, MockFan).

import Foundation

struct FanDevice: Identifiable, Hashable, Codable {
    let id: UUID
    let name: String
}

@MainActor
protocol FanControlling: AnyObject {
    /// The same states as the trainer: Bluetooth off, idle, searching, connecting and connected by name.
    var state: TrainerState { get }
    var devices: [FanDevice] { get }
    /// The percent the fan was last set to or reported, nil before either.
    var percent: Int? { get }
    func startScan()
    func stopScan()
    func connect(_ device: FanDevice)
    func disconnect()
    /// Connects the fan this Mac used last, if there is one.
    func reconnectRemembered()
    /// 0 turns the fan off; anything else runs it at that percent.
    func setPercent(_ percent: Int)
}

extension FanControlling {
    var isConnected: Bool {
        if case .connected = state { return true }
        return false
    }

    var connectedName: String? {
        if case .connected(let name) = state { return name }
        return nil
    }
}
