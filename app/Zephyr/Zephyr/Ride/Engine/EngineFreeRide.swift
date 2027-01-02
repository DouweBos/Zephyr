// Ride/Engine/EngineFreeRide.swift
// Zephyr
//
// The ride engine's free ride (ride_free_ride_*): an open road that grows at each junction the way the rider chose to
// turn, and where one stopped, so the next carries on from there.

import Foundation
import RideEngineC
import ZephyrKit

/// Where a free ride stopped: the road it was on, which way, how far along, and the road's name for the picker.
nonisolated struct FreeRideSpot: Hashable, Sendable, Codable {
    let road: Int
    let forward: Bool
    let metres: Double
    let name: String?

    init?(_ o: Any?) {
        guard let o = o as? [String: Any], let road = o["road"] as? Int else { return nil }
        self.road = road
        forward = o["forward"] as? Bool ?? true
        metres = o["metres"] as? Double ?? 0
        name = o["roadName"] as? String
    }

    func roadName() -> String? { name }

    var json: [String: Any] { ["road": road, "forward": forward, "metres": metres] }
}

@MainActor
final class EngineFreeRide {
    static let routeID = "free-ride"

    private let handle: OpaquePointer
    /// The road so far, and as the ride engine takes it.
    private(set) var route: Route
    private(set) var routeJSON: [String: Any]
    /// How far along its first road the rider starts.
    let startM: Double
    private(set) var traversals: [Traversal] = []
    /// The junction coming up, and the first 600 m of the road the chosen turn takes past it.
    private(set) var nextJunction: Junction?
    private(set) var turnRoad: [RoadSample] = []
    /// Said while the ride turns round offline at the edge of the ground on the device.
    private(set) var warning: String?
    /// The turn at the next junction; changeable until the rider is within sight of it.
    var turn: Turn = .straight {
        didSet {
            ride_free_ride_set_turn(handle, turn == .left ? 0 : turn == .right ? 2 : 1)
            refresh()
        }
    }

    /// From a spot (nil: Market Square), or along a checkpoint's road; nil when the engine has no world to ride.
    init?(from spot: FreeRideSpot? = nil, traversals: [Traversal]? = nil) {
        var from: [String: Any] = spot?.json ?? [:]
        if let traversals { from = ["traversals": traversals.map { [$0.road, $0.forward] as [Any] }] }
        guard EngineRoutes.loadDesign(), let data = try? JSONSerialization.data(withJSONObject: from),
              let handle = ride_free_ride_create(String(decoding: data, as: UTF8.self)) else { return nil }
        self.handle = handle
        startM = ride_free_ride_start_m(handle)
        guard let road = Self.road(handle) else {
            ride_free_ride_destroy(handle)
            return nil
        }
        (route, routeJSON) = road
        refresh()
    }

    deinit {
        ride_free_ride_destroy(handle)
    }

    /// Market Square's spot, where free rides start unless asked to carry on.
    static var marketSquare: FreeRideSpot? {
        guard EngineRoutes.loadDesign(), let text = ride_free_ride_market_square() else { return nil }
        return FreeRideSpot(try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8)))
    }

    private static func road(_ handle: OpaquePointer) -> (Route, [String: Any])? {
        guard let text = ride_free_ride_route(handle) else { return nil }
        let data = Data(String(cString: text).utf8)
        guard let route = Route(engineJSON: data), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (route, json)
    }

    private func status(at distanceM: Double) -> [String: Any] {
        guard let text = ride_free_ride_status(handle, distanceM) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8))) as? [String: Any] ?? [:]
    }

    private func refresh() {
        let s = status(at: 0)
        traversals = (s["traversals"] as? [[Any]] ?? []).compactMap { t in
            (t.first as? Int).map { Traversal(road: $0, forward: t.last as? Bool ?? true) }
        }
        nextJunction = (s["junction"] as? [String: Any]).flatMap { j in
            (j["id"] as? String).map { Junction(id: $0, name: j["name"] as? String ?? $0, x: j["x"] as? Double ?? 0,
                                                 y: j["y"] as? Double ?? 0, elevationM: j["elevationM"] as? Double ?? 0) }
        }
        turnRoad = (s["turnRoad"] as? [[Double]] ?? []).filter { $0.count == 3 }.map { RoadSample(x: $0[0], y: $0[1], elevationM: $0[2]) }
        warning = s["warning"] as? String
    }

    /// Where the road ahead ends, so the HUD can count down to the junction.
    func metresToJunction(from distanceM: Double) -> Double { route.lengthM - distanceM }

    /// Adds the next road once the rider is within sight of the junction; true when the road grew.
    func extendIfNeeded(at distanceM: Double) -> Bool {
        guard ride_free_ride_extend(handle, distanceM) == 1, let road = Self.road(handle) else { return false }
        (route, routeJSON) = road
        // Setting the turn reads the status again: the road so far and any warning.
        turn = .straight
        return true
    }

    /// The junction's turn cards `distanceM` in: the nearest one laid ahead, else the one still to choose.
    func turnCards(at distanceM: Double) -> TurnChoice? {
        guard let text = ride_free_ride_turn_cards(handle, distanceM) else { return nil }
        return TurnChoice(engineJSON: Data(String(cString: text).utf8))
    }

    /// Where on the island the rider is, `distanceM` in, to carry on from next time.
    func spot(at distanceM: Double) -> FreeRideSpot? { FreeRideSpot(status(at: distanceM)["spot"]) }
}
