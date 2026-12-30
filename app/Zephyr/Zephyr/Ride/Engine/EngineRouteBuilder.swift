// Ride/Engine/EngineRouteBuilder.swift
// Zephyr
//
// The ride engine's route builder (ride_builder_*): the drawing routed along the roads, its edits, heights and
// profile, and the map's tiles ready to paint, each a job of the imports it was made from.

import Foundation
import RideEngineC
import ZephyrKit

/// The drawing as the engine keeps it.
nonisolated struct DrawnState: Equatable, Sendable {
    var waypoints: [GeoPoint] = []
    /// `legs[i]` joins `waypoints[i]` to `waypoints[i + 1]`.
    var legs: [[GeoPoint]] = []
    /// A loop's way from the last point back to the first.
    var closing: [GeoPoint]?
    var line: [GeoPoint] = []
    var shape = RouteShape.outAndBack
    var lapM = 0.0
    var canBuild = false

    var isEmpty: Bool { waypoints.isEmpty }

    init() {}

    init(_ o: [String: Any]) {
        waypoints = GeoPoint.list(o["waypoints"])
        legs = (o["legs"] as? [Any] ?? []).map(GeoPoint.list)
        closing = o["closing"] is [Any] ? GeoPoint.list(o["closing"]) : nil
        line = GeoPoint.list(o["line"])
        shape = RouteShape(rawValue: o["shape"] as? String ?? "") ?? .outAndBack
        lapM = o["lapM"] as? Double ?? 0
        canBuild = o["canBuild"] as? Bool ?? false
    }
}

nonisolated final class EngineRouteBuilder: @unchecked Sendable {
    let imports: EngineImports
    let handle: OpaquePointer

    init(imports: EngineImports) {
        self.imports = imports
        handle = ride_builder_create(imports.handle)
    }

    deinit {
        ride_builder_destroy(handle)
    }

    var state: DrawnState {
        guard let text = ride_builder_state(handle),
              let o = try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8)) as? [String: Any] else { return DrawnState() }
        return DrawnState(o)
    }

    /// One edit (see ride_builder_edit): the drawing after it, and why the loop couldn't close, if it couldn't.
    func edit(_ op: [String: Any]) async throws -> (state: DrawnState, error: String?) {
        let text = String(decoding: try JSONSerialization.data(withJSONObject: op), as: UTF8.self)
        let handle = handle
        let done = try await imports.object { _ in ride_builder_edit(handle, text) }
        return (DrawnState(done["state"] as? [String: Any] ?? [:]), done["error"] as? String)
    }

    /// The drawing's heights every 10 m, climbing over a lap, and its profile as a route.
    func heights() async throws -> (heights: [Double], lapGainM: Double?, profile: Route?) {
        let handle = handle
        let done = try await imports.object { _ in ride_builder_heights(handle) }
        let profile = (done["profile"] as? [String: Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }
            .flatMap(Route.init(engineJSON:))
        return ((done["heights"] as? [Double]) ?? [], done["lapGainM"] as? Double, profile)
    }

    /// A map tile ready to paint (see ride_builder_map_tile), as its JSON.
    func mapTile(_ tile: MapTile) async throws -> Data {
        let handle = handle
        return try await imports.run { _ in ride_builder_map_tile(handle, Int32(tile.z), Int32(tile.x), Int32(tile.y)) }
    }
}
