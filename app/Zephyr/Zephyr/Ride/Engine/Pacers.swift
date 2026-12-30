// Ride/Engine/Pacers.swift
// Zephyr
//
// The pacer ladder and how many riders the worlds draw, from the ride engine (ride_engine_pacers,
// ride_engine_drawn_riders).

import Foundation
import RideEngineC
import ZephyrKit

extension Pacer {
    /// The six pacers for a rider of `ftp` and `kg`, the one nearest `steadyTarget` (W/kg) suggested.
    static func ladder(ftp: Double, kg: Double, steadyTarget: Double? = nil) -> [Pacer] {
        guard let text = ride_engine_pacers(ftp, kg, steadyTarget ?? .nan) else { return [] }
        return (try? JSONDecoder().decode([Pacer].self, from: Data(String(cString: text).utf8))) ?? []
    }

    /// How many riders the worlds draw besides you; the last six are the pacers'.
    static var drawnRiders: Int { Int(ride_engine_drawn_riders()) }

    /// A pacer picked by name (any part, any case), id or W/kg, as `-ZephyrPacer` and ride scripts name them.
    func matches(_ pick: String) -> Bool {
        if let number = Double(pick) { return Int(number) == id || abs(number - wattsPerKg) < 0.05 }
        return name.localizedCaseInsensitiveContains(pick)
    }
}
