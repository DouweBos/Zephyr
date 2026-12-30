// Domain/PlaceSearch.swift
// Zephyr
//
// Finding a town or a climb by name for the route builder's map: MapKit's search on the device, a few fixed places
// in the mock so it stays offline.

import Foundation
import MapKit
import ZephyrKit

protocol PlaceSearching: Sendable {
    /// The best match's location, or nil when nothing matches.
    func place(named query: String) async -> GeoPoint?
}

struct MapKitPlaceSearch: PlaceSearching {
    func place(named query: String) async -> GeoPoint? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.address, .pointOfInterest]
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        let coordinate: CLLocationCoordinate2D
        if #available(macOS 26, iOS 26, *) {
            coordinate = item.location.coordinate
        } else {
            coordinate = item.placemark.coordinate
        }
        return GeoPoint(lat: coordinate.latitude, lon: coordinate.longitude)
    }
}

/// A few places by name, without the network.
struct MockPlaceSearch: PlaceSearching {
    static let places: [String: GeoPoint] = [
        "huy": GeoPoint(lat: 50.519, lon: 5.240),
        "alpe d'huez": GeoPoint(lat: 45.092, lon: 6.070),
        "bedoin": GeoPoint(lat: 44.124, lon: 5.179),
        "girona": GeoPoint(lat: 41.979, lon: 2.821),
        "oudenaarde": GeoPoint(lat: 50.845, lon: 3.604)
    ]

    func place(named query: String) async -> GeoPoint? {
        let key = query.lowercased().trimmingCharacters(in: .whitespaces)
        return Self.places.first { key.contains($0.key) || $0.key.contains(key) && !key.isEmpty }?.value
    }
}
