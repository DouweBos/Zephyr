// Domain/WeatherStore.swift
// Zephyr
//
// The forecast where the rider rides, and which planned outdoor sessions it rules out.

import CoreLocation
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class WeatherStore {
    enum Phase: Equatable {
        case idle, loading, ready, failed(String)
    }

    private(set) var forecast: [HourlyForecast] = []
    private(set) var phase: Phase = .idle
    private(set) var placeName: String?
    /// Where the forecast is for: the training area the backend plans weather swaps for.
    private(set) var place: Place?
    @ObservationIgnored private let provider: any WeatherProviding
    @ObservationIgnored private let location: any LocationProviding

    init(provider: any WeatherProviding, location: any LocationProviding) {
        self.provider = provider
        self.location = location
    }

    func refresh() async {
        phase = .loading
        do {
            let place = try await location.currentLocation()
            self.place = place
            placeName = place.name
            forecast = try await provider.hourlyForecast(
                latitude: place.latitude, longitude: place.longitude, from: .now, to: .now.addingTimeInterval(10 * 86_400))
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// The device's location as a training area, for onboarding's Use my location; nil when it's refused or unknown.
    func currentArea() async -> TrainingArea? {
        guard let place = try? await location.currentLocation() else { return nil }
        return TrainingArea(latitude: place.latitude, longitude: place.longitude, name: place.name)
    }

    /// Previews skip location and the network.
    func loadForPreview(_ forecast: [HourlyForecast], place: String) {
        self.forecast = forecast
        placeName = place
        phase = .ready
    }

    func verdict(for session: PlannedSession, thresholds: WeatherThresholds) -> WeatherVerdict? {
        guard session.isOutdoorRide, !forecast.isEmpty else { return nil }
        let verdict = WeatherEvaluator.evaluate(session: session, forecast: forecast, thresholds: thresholds)
        return verdict.hours.isEmpty ? nil : verdict
    }

    /// Outdoor sessions in the next few days whose forecast fails, soonest first.
    func flagged(in sessions: [PlannedSession], thresholds: WeatherThresholds, days: Int = 4) -> [(PlannedSession, WeatherVerdict)] {
        let horizon = Calendar.training.startOfDay(for: .now).addingTimeInterval(Double(days) * 86_400)
        return sessions.filter { $0.date < horizon && $0.status == .planned }.compactMap { session in
            guard let verdict = verdict(for: session, thresholds: thresholds), !verdict.passes else { return nil }
            return (session, verdict)
        }
    }
}

struct Place: Equatable {
    var latitude: Double
    var longitude: Double
    var name: String?
}

@MainActor
protocol LocationProviding: AnyObject {
    func currentLocation() async throws -> Place
}

enum LocationError: LocalizedError {
    case denied
    var errorDescription: String? { "Allow location access so Zephyr can check the forecast where you ride." }
}

/// One-shot Core Location fix, reverse-geocoded for the weather card.
@MainActor
final class CoreLocationProvider: NSObject, LocationProviding, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var cached: Place?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func currentLocation() async throws -> Place {
        if let cached { return cached }
        let location = try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            switch manager.authorizationStatus {
            case .notDetermined: manager.requestWhenInUseAuthorization()
            case .denied, .restricted: finish(.failure(LocationError.denied))
            default: manager.requestLocation()
            }
        }
        let name = try? await CLGeocoder().reverseGeocodeLocation(location).first?.locality
        let place = Place(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, name: name)
        cached = place
        return place
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            switch manager.authorizationStatus {
            case .notDetermined: break
            case .denied, .restricted: self.finish(.failure(LocationError.denied))
            default: if self.continuation != nil { self.manager.requestLocation() }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in self.finish(.success(location)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(.failure(error)) }
    }
}
