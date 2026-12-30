import Foundation
@testable import Zephyr

extension ZephyrRideSession {
    /// One ride second at the ticker's 20 Hz.
    func second() {
        for _ in 0..<20 { tick(dt: 0.05) }
    }
}

/// The longest SIM-to-ERG handover, as the ride engine's `sim::workout::handover` eases it.
enum TrainerHandover {
    static let longestSeconds = 10
}
