// Mocks/MockHealthSource.swift
// Zephyr
//
// Fixture watch readings for previews, tests and `-ZephyrMock YES`: a steady baseline, then a low-HRV week.

import Foundation
import ZephyrKit

final class MockHealthSource: HealthReadingsSource {
    let isAvailable: Bool
    private(set) var accessRequests = 0
    private let data: HealthReadings?

    /// `data` nil reads the fixtures up to the day asked for; `.empty` stands in for a rider who refused access.
    init(available: Bool = true, data: HealthReadings? = nil) {
        isAvailable = available
        self.data = data
    }

    func requestAccess() async throws { accessRequests += 1 }

    func readings(from start: Date, to end: Date) async throws -> HealthReadings {
        data ?? Fixtures.healthReadings(endingAt: end)
    }
}
