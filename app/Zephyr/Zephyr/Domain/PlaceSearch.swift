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
    func place(named query: String) async -> RoadRouter.Point?
}

struct MapKitPlaceSearch: PlaceSearching {
    func place(named query: String) async -> RoadRouter.Point? {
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
        return RoadRouter.Point(lat: coordinate.latitude, lon: coordinate.longitude)
    }
}

/// A few places by name, without the network.
struct MockPlaceSearch: PlaceSearching {
    static let places: [String: RoadRouter.Point] = [
        "huy": RoadRouter.Point(lat: 50.519, lon: 5.240),
        "alpe d'huez": RoadRouter.Point(lat: 45.092, lon: 6.070),
        "bedoin": RoadRouter.Point(lat: 44.124, lon: 5.179),
        "girona": RoadRouter.Point(lat: 41.979, lon: 2.821),
        "oudenaarde": RoadRouter.Point(lat: 50.845, lon: 3.604)
    ]

    func place(named query: String) async -> RoadRouter.Point? {
        let key = query.lowercased().trimmingCharacters(in: .whitespaces)
        return Self.places.first { key.contains($0.key) || $0.key.contains(key) && !key.isEmpty }?.value
    }
}
