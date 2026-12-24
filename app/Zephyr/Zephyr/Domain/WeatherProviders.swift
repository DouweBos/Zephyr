// Domain/WeatherProviders.swift
// Zephyr
//
// WeatherKit first; Open-Meteo when WeatherKit isn't available (builds signed without the capability).

import Foundation
import WeatherKit
import CoreLocation
import ZephyrKit

final class WeatherKitProvider: WeatherProviding {
    private let fallback = OpenMeteoProvider()

    func hourlyForecast(latitude: Double, longitude: Double, from: Date, to: Date) async throws -> [HourlyForecast] {
        do {
            let location = CLLocation(latitude: latitude, longitude: longitude)
            let hourly = try await WeatherService.shared.weather(for: location, including: .hourly(startDate: from, endDate: to))
            return hourly.forecast.map { hour in
                HourlyForecast(
                    date: hour.date, temperatureC: hour.temperature.converted(to: .celsius).value,
                    precipitationChance: hour.precipitationChance,
                    precipitationMM: hour.precipitationAmount.converted(to: .millimeters).value,
                    windSpeedKph: hour.wind.speed.converted(to: .kilometersPerHour).value,
                    windGustKph: hour.wind.gust?.converted(to: .kilometersPerHour).value,
                    symbol: hour.symbolName, condition: hour.condition.description)
            }
        } catch {
            // Missing entitlement or no WeatherKit service: the free fallback keeps swaps working.
            return try await fallback.hourlyForecast(latitude: latitude, longitude: longitude, from: from, to: to)
        }
    }
}

/// Open-Meteo's free forecast API, no key needed.
final class OpenMeteoProvider: WeatherProviding {
    private struct Response: Decodable {
        // Open-Meteo's field names are snake_case.
        struct Hourly: Decodable {
            var time: [String]
            var temperature2m: [Double]
            var precipitationProbability: [Double?]
            var precipitation: [Double?]
            var windSpeed10m: [Double]
            var windGusts10m: [Double?]
            var weatherCode: [Int]
        }
        var hourly: Hourly
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    func hourlyForecast(latitude: Double, longitude: Double, from: Date, to: Date) async throws -> [HourlyForecast] {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            .init(name: "latitude", value: String(latitude)), .init(name: "longitude", value: String(longitude)),
            .init(name: "hourly", value: "temperature_2m,precipitation_probability,precipitation,wind_speed_10m,wind_gusts_10m,weather_code"),
            .init(name: "forecast_days", value: "10"), .init(name: "timezone", value: "UTC")
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let hourly = try Self.decoder.decode(Response.self, from: data).hourly
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd'T'HH:mm"
        parser.timeZone = TimeZone(identifier: "UTC")
        return hourly.time.indices.compactMap { i in
            guard let date = parser.date(from: hourly.time[i]), date >= from.addingTimeInterval(-3600), date <= to else { return nil }
            let (symbol, condition) = Self.describe(hourly.weatherCode[i])
            return HourlyForecast(
                date: date, temperatureC: hourly.temperature2m[i], precipitationChance: (hourly.precipitationProbability[i] ?? 0) / 100,
                precipitationMM: hourly.precipitation[i] ?? 0, windSpeedKph: hourly.windSpeed10m[i],
                windGustKph: hourly.windGusts10m[i], symbol: symbol, condition: condition)
        }
    }

    /// WMO weather codes to an SF Symbol and words.
    static func describe(_ code: Int) -> (String, String) {
        switch code {
        case 0: ("sun.max", "Clear")
        case 1...3: ("cloud.sun", "Partly cloudy")
        case 45, 48: ("cloud.fog", "Fog")
        case 51...57: ("cloud.drizzle", "Drizzle")
        case 61...67, 80...82: ("cloud.rain", "Rain")
        case 71...77, 85, 86: ("cloud.snow", "Snow")
        case 95...99: ("cloud.bolt.rain", "Thunderstorms")
        default: ("cloud", "Cloudy")
        }
    }
}
