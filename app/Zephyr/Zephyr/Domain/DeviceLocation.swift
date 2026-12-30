// Domain/DeviceLocation.swift
// Zephyr
//
// The device's location, only for onboarding's Use my location: the backend reads the forecast for the training area.

import CoreLocation
import Foundation
import Observation
import ZephyrKit

struct Place: Equatable {
    var latitude: Double
    var longitude: Double
    var name: String?
}

@MainActor
protocol LocationProviding: AnyObject {
    func currentLocation() async throws -> Place
}

extension LocationProviding {
    /// The device's location as a training area; nil when it's refused or unknown.
    func currentArea() async -> TrainingArea? {
        guard let place = try? await currentLocation() else { return nil }
        return TrainingArea(latitude: place.latitude, longitude: place.longitude, name: place.name)
    }
}

enum LocationError: LocalizedError {
    case denied
    var errorDescription: String? { "Allow location access so Zephyr can set where you ride." }
}

/// One-shot Core Location fix, reverse-geocoded for the area's name.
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
