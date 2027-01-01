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
    /// The tier once the heat has held for 30 s, so the frame rate steps cleanly rather than flipping.
    private(set) var held = RideTierHold()
    /// Auto held at 30 because the device can't hold 60, and the once-a-ride note saying so.
    private(set) var holdsThirty = false
    private(set) var showsPacingNote = false
    @ObservationIgnored private var budget = RideFrameBudget()
    @ObservationIgnored private var notedPacing = false
    @ObservationIgnored private var budgetRate: Int?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var recheck: Task<Void, Never>?

    var quality: RideQuality {
        #if os(iOS)
        LaunchOptions.rideQuality ?? held.tier
        #else
        .full
        #endif
    }

    /// The frame rate the ride is locked to on an iPad or iPhone, from the rider's setting; nil on the Mac.
    func frameRate(_ setting: RideFrameRate) -> Int? {
        #if os(iOS)
        setting.rate(quality: quality, thermal: thermal, holdsThirty: holdsThirty)
        #else
        nil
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

    /// A refresh of the world at Auto: how long since the last and how long its own work took, at `now` seconds.
    func recordFrame(gap: TimeInterval, work: TimeInterval, now: TimeInterval, setting: RideFrameRate) {
        guard setting == .auto, let rate = frameRate(setting) else { return }
        // Measured only at 60, or at 30 while held there for pacing; a tier's own 30 isn't the budget's to lift.
        let measured = rate == 60 || holdsThirty
        if budgetRate != rate || !measured { budget.restart() }
        budgetRate = rate
        guard measured, budget.record(gap: gap, work: work, rate: rate, now: now, thermal: thermal) else { return }
        holdsThirty = budget.holdsThirty
        guard holdsThirty, !notedPacing else { return }
        notedPacing = true
        showsPacingNote = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            self?.showsPacingNote = false
        }
    }

    func start() {
        guard observers.isEmpty else { return }
        // A ride opens straight at the tier the device is in; only later changes wait.
        let info = ProcessInfo.processInfo
        held = RideTierHold(tier: RideQuality.tier(thermal: info.thermalState, lowPower: info.isLowPowerModeEnabled))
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
        recheck?.cancel()
        recheck = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        #if os(iOS)
        UIDevice.current.isBatteryMonitoringEnabled = false
        #endif
    }

    private func read() {
        thermal = ProcessInfo.processInfo.thermalState
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        holdTier()
        #if os(iOS)
        let device = UIDevice.current
        // -1 on the simulator and before monitoring starts: no warning rather than a wrong one.
        batteryLevel = device.batteryLevel < 0 ? nil : device.batteryLevel
        charging = device.batteryState == .charging || device.batteryState == .full
        #endif
    }

    /// Steps the held tier toward the heat's, and looks again when a waiting tier falls due.
    private func holdTier(now: Date = .now) {
        held.update(RideQuality.tier(thermal: thermal, lowPower: lowPower), now: now, immediate: thermal == .critical)
        recheck?.cancel()
        guard let due = held.due else { return }
        recheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow) + 0.1))
            guard !Task.isCancelled else { return }
            self?.holdTier()
        }
    }
}
