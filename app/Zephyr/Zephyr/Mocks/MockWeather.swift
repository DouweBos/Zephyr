// Mocks/MockWeather.swift
// Zephyr
//
// Fixture forecast and a fixed place, for previews, tests and `-ZephyrMock YES`.

import Foundation
import ZephyrKit

final class MockWeatherProvider: WeatherProviding {
    func hourlyForecast(latitude: Double, longitude: Double, from: Date, to: Date) async throws -> [HourlyForecast] {
        Fixtures.forecast(from: from)
    }
}

@MainActor
final class MockLocation: LocationProviding {
    func currentLocation() async throws -> Place { Place(latitude: 52.09, longitude: 5.12, name: "Utrecht") }
}
