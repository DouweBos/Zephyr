// Domain/FanStore.swift
// Zephyr
//
// One rider's smart fan: the Mac's fan beside the trainer, driven through the ride by the rider's own mode and curves,
// kept in their settings. ZephyrKit's `FanDirector` decides each write.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class FanStore {
    @ObservationIgnored let device: any FanControlling
    private(set) var settings: FanSettings
    /// Nil keeps settings in memory (the mock's lone session).
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var director: FanDirector
    static let settingsKey = "ZephyrFanSettings"

    init(device: any FanControlling, defaults: UserDefaults?) {
        self.device = device
        self.defaults = defaults
        let saved = defaults?.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(FanSettings.self, from: $0) }
        settings = saved ?? .standard
        director = FanDirector(settings: saved ?? .standard)
    }

    var isConnected: Bool { device.isConnected }

    /// `keep` false changes only this ride's fan, as a ride script does.
    func setSettings(_ settings: FanSettings, keep: Bool = true) {
        self.settings = settings
        director.use(settings)
        if keep, let data = try? JSONEncoder().encode(settings) { defaults?.set(data, forKey: Self.settingsKey) }
    }

    func setMode(_ mode: FanMode, keep: Bool = true) {
        var settings = settings
        settings.mode = mode
        setSettings(settings, keep: keep)
    }

    func setFixedPercent(_ percent: Int) {
        var settings = settings
        settings.mode = .fixed
        settings.fixedPercent = percent
        setSettings(settings)
    }

    /// A ride second (or a pause): the fan follows what the rider chose, written only when the director says so.
    func ride(speedKph: Double, heartRate: Double?, thresholdHeartRate: Double, paused: Bool, at time: TimeInterval) {
        guard device.isConnected,
              let percent = director.update(speedKph: speedKph, heartRate: heartRate, thresholdHeartRate: thresholdHeartRate,
                                            paused: paused, at: time) else { return }
        device.setPercent(percent)
    }

    /// The ride is over: the fan goes off.
    func rideEnded() {
        let wasRunning = director.sent != nil
        let off = director.end()
        if wasRunning, device.isConnected { device.setPercent(off) }
    }
}
