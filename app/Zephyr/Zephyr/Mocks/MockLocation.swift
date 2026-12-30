// Mocks/MockLocation.swift
// Zephyr
//
// A fixed place, for previews, tests and `-ZephyrMock YES`.

import Foundation
import ZephyrKit

@MainActor
final class MockLocation: LocationProviding {
    func currentLocation() async throws -> Place { Place(latitude: 52.09, longitude: 5.12, name: "Utrecht") }
}
