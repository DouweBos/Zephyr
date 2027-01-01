// Ride/Device/RideDeviceConditions.swift
// Zephyr
//
// How hard an iPad or iPhone may draw the ride, from its heat and Low Power Mode, and when its battery is worth a word.

import Foundation

/// The ride engine's quality tier (ride_core's `QualityTier`), with the frame rate the display link is capped to.
enum RideQuality: UInt8, Equatable {
    case full = 0, balanced = 1, saver = 2

    /// Warm steps down a tier, hot or Low Power Mode to Saver; the Mac, with its fans and mains, stays Full.
    static func tier(thermal: ProcessInfo.ThermalState, lowPower: Bool) -> RideQuality {
        if lowPower { return .saver }
        switch thermal {
        case .nominal: return .full
        case .fair: return .balanced
        case .serious, .critical: return .saver
        @unknown default: return .saver
        }
    }

    var maxFrameRate: Int { self == .saver ? 30 : 60 }

    /// At critical heat the ride suggests riding on with the world off.
    static func suggestsNumbersOnly(thermal: ProcessInfo.ThermalState) -> Bool { thermal == .critical }
}

enum RideBatteryWarning: Equatable {
    case none
    /// Under 20%, not charging.
    case low(percent: Int)
    /// Under 10%, not charging: in red.
    case critical(percent: Int)

    /// `level` 0–1, nil when the device can't tell (the simulator, the Mac).
    static func warning(level: Float?, charging: Bool) -> RideBatteryWarning {
        guard let level, level >= 0, !charging else { return .none }
        let percent = Int((level * 100).rounded())
        if percent < 10 { return .critical(percent: percent) }
        if percent < 20 { return .low(percent: percent) }
        return .none
    }

    var message: String? {
        switch self {
        case .none: nil
        case .low(let percent), .critical(let percent): "Battery \(percent)%: plug in to finish the ride"
        }
    }
}
