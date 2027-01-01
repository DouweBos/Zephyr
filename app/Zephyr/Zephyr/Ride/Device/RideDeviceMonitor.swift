// Ride/Device/RideDeviceMonitor.swift
// Zephyr
//
// Watches an iPad's or iPhone's heat, Low Power Mode and battery while it rides, for the quality tier and the banners.
// The Mac watches nothing and stays at Full.

import Foundation
import Observation
#if os(iOS)
import UIKit
#endif

@MainActor
@Observable
final class RideDeviceMonitor {
    private(set) var thermal = ProcessInfo.ThermalState.nominal
    private(set) var lowPower = false
    private(set) var batteryLevel: Float?
    private(set) var charging = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    var quality: RideQuality {
        #if os(iOS)
        LaunchOptions.rideQuality ?? RideQuality.tier(thermal: thermal, lowPower: lowPower)
        #else
        .full
        #endif
    }

    var battery: RideBatteryWarning { .warning(level: batteryLevel, charging: charging) }

    var suggestsNumbersOnly: Bool {
        #if os(iOS)
        RideQuality.suggestsNumbersOnly(thermal: thermal)
        #else
        false
        #endif
    }

    func start() {
        guard observers.isEmpty else { return }
        read()
        let center = NotificationCenter.default
        var names: [Notification.Name] = [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange]
        #if os(iOS)
        UIDevice.current.isBatteryMonitoringEnabled = true
        names += [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification]
        #endif
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.read() }
            }
        }
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        #if os(iOS)
        UIDevice.current.isBatteryMonitoringEnabled = false
        #endif
    }

    private func read() {
        thermal = ProcessInfo.processInfo.thermalState
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        #if os(iOS)
        let device = UIDevice.current
        // -1 on the simulator and before monitoring starts: no warning rather than a wrong one.
        batteryLevel = device.batteryLevel < 0 ? nil : device.batteryLevel
        charging = device.batteryState == .charging || device.batteryState == .full
        #endif
    }
}
