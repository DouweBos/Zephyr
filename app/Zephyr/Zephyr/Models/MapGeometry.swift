// Models/MapGeometry.swift
// Zephyr
//
// The route builder's map in the app's terms: a point on the real map, the Web Mercator tiles it's drawn in, and a
// drawn route's shape and points as the engine keeps them with its island.

import Foundation

/// A point on the real map.
nonisolated struct GeoPoint: Hashable, Sendable {
    let lat: Double
    let lon: Double

    /// `[lat, lon]`, as the engine writes points.
    init?(_ pair: Any?) {
        guard let pair = pair as? [Double], pair.count == 2 else { return nil }
        self.init(lat: pair[0], lon: pair[1])
    }

    init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }

    var pair: [Double] { [lat, lon] }

    static func list(_ value: Any?) -> [GeoPoint] { (value as? [[Double]] ?? []).compactMap(GeoPoint.init) }
}

/// A Web Mercator ("slippy map") tile, as OpenFreeMap's are cut.
nonisolated struct MapTile: Hashable, Sendable {
    let z: Int, x: Int, y: Int

    /// Web Mercator in 0...1, y down from the north.
    static func unit(lat: Double, lon: Double) -> (x: Double, y: Double) {
        let clamped = min(85.05, max(-85.05, lat)) * .pi / 180
        return ((lon + 180) / 360, (1 - log(tan(clamped) + 1 / cos(clamped)) / .pi) / 2)
    }

    /// A point in Web Mercator's 0...1 square as latitude and longitude.
    static func latLon(unitX x: Double, unitY y: Double) -> (lat: Double, lon: Double) {
        (atan(sinh(.pi * (1 - 2 * y))) * 180 / .pi, x * 360 - 180)
    }

    /// A point inside the tile, `u` and `v` in 0...1 from its north-west corner.
    func latLon(u: Double, v: Double) -> (lat: Double, lon: Double) {
        let n = Double(1 << z)
        return Self.latLon(unitX: (Double(x) + u) / n, unitY: (Double(y) + v) / n)
    }
}

/// Out and back, or round a loop.
nonisolated enum RouteShape: String, Sendable, CaseIterable {
    case outAndBack
    case loop
}

/// A drawn route's points and shape, kept with its island so the builder can reopen it.
nonisolated struct RoutePlan: Hashable, Sendable {
    let points: [GeoPoint]
    let shape: RouteShape
    let name: String?
}
