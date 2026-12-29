// Ride/FreeRideMemory.swift
// Zephyr
//
// Where this rider's last free ride ended, so the next one carries on from there.

import Foundation
import Observation
import ZephyrKit

@Observable
@MainActor
final class FreeRideMemory {
    private(set) var last: FreeRideSpot?
    /// Nil keeps it in memory (the mock's lone session).
    @ObservationIgnored private let defaults: UserDefaults?
    static let key = "ZephyrLastFreeRideSpot"

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        last = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(FreeRideSpot.self, from: $0) }
    }

    func remember(_ spot: FreeRideSpot) {
        last = spot
        if let data = try? JSONEncoder().encode(spot) { defaults?.set(data, forKey: Self.key) }
    }

    /// Where the next free ride starts: where the last ended, or Market Square when asked or when there's none yet.
    func start(fromMarketSquare: Bool) -> FreeRideSpot {
        fromMarketSquare ? .marketSquare() : last ?? .marketSquare()
    }
}
