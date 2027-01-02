// Ride/Lobby/RouteTable/RouteTableModel.swift
// Zephyr
//
// The lobby's route table: every route with its world, distance, climbing, difficulty, estimated time and whether
// you've ridden it, sorted by a column and filtered by world and by done.

import Foundation
import ZephyrKit

/// Where a route is: Aeolia, the classic climbs' islands, or one of your own.
enum RouteWorld: String, CaseIterable, Identifiable {
    case aeolia, classicClimbs, yourRoutes

    var id: Self { self }

    var title: String {
        switch self {
        case .aeolia: "Aeolia"
        case .classicClimbs: "Classic climb islands"
        case .yourRoutes: "Your routes"
        }
    }
}

struct RouteTableRow: Identifiable, Hashable {
    let route: Route
    let world: RouteWorld
    /// Minutes at the lobby's estimate (70% of FTP, as the route cards).
    let minutes: Int
    let done: Bool

    var id: String { route.id }
    var name: String { route.name }
    var lengthM: Double { route.lengthM }
    var gainM: Double { route.gainM }
    var difficulty: Int { Self.difficulty(lengthM: route.lengthM, gainM: route.gainM) }

    static func == (a: RouteTableRow, b: RouteTableRow) -> Bool { a.id == b.id && a.minutes == b.minutes && a.done == b.done }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// 1 to 5 by climbing per kilometre (under 5, 10, 15, 22 m/km and over), one more past 60 km.
    static func difficulty(lengthM: Double, gainM: Double) -> Int {
        let perKm = gainM / max(lengthM / 1000, 0.1)
        let steep = perKm < 5 ? 1 : perKm < 10 ? 2 : perKm < 15 ? 3 : perKm < 22 ? 4 : 5
        return min(5, steep + (lengthM > 60_000 ? 1 : 0))
    }
}

enum RouteSortColumn: String, CaseIterable, Identifiable {
    case name, distance, climbing, time

    var id: Self { self }

    var title: String {
        switch self {
        case .name: "Route"
        case .distance: "Distance"
        case .climbing: "Climbing"
        case .time: "Time"
        }
    }
}

enum RouteDoneFilter: String, CaseIterable, Identifiable {
    case all, done, notDone

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "Done or not"
        case .done: "Done"
        case .notDone: "Not done"
        }
    }
}

struct RouteTableQuery: Equatable {
    var sort = RouteSortColumn.name
    var ascending = true
    /// Nil for every world.
    var world: RouteWorld?
    var done = RouteDoneFilter.all

    /// Picking the sorted column again flips it; a new column sorts its natural way (names A–Z, numbers low first).
    mutating func sort(by column: RouteSortColumn) {
        if sort == column { ascending.toggle() } else { sort = column; ascending = true }
    }

    func apply(_ rows: [RouteTableRow]) -> [RouteTableRow] {
        let kept = rows.filter { row in
            (world == nil || row.world == world) && (done == .all || row.done == (done == .done))
        }
        return kept.sorted { a, b in
            let order: ComparisonResult = switch sort {
            case .name: a.name.localizedStandardCompare(b.name)
            case .distance: Self.compare(a.lengthM, b.lengthM)
            case .climbing: Self.compare(a.gainM, b.gainM)
            case .time: Self.compare(a.minutes, b.minutes)
            }
            let settled = order == .orderedSame ? a.name.localizedStandardCompare(b.name) : order
            return ascending ? settled == .orderedAscending : settled == .orderedDescending
        }
    }

    private static func compare<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a < b ? .orderedAscending : a > b ? .orderedDescending : .orderedSame
    }
}

extension AppSession {
    /// Every route the lobby offers as a table row: Aeolia's, the classic climbs and your own.
    func routeTableRows() -> [RouteTableRow] {
        let physics = ridePhysics, power = training.ftp * 0.7
        func row(_ route: Route, _ world: RouteWorld) -> RouteTableRow {
            RouteTableRow(route: route, world: world, minutes: Int(physics.estimatedSeconds(for: route, power: power) / 60),
                          done: routeBadge(for: route.id)?.isEarned ?? false)
        }
        // Offline, only routes whose world tiles are on the device.
        let offered = EngineTiles.status.isOffered
        return EngineRoutes.aeolia.filter(offered).map { row($0, .aeolia) } + EngineRoutes.classics.filter(offered).map { row($0, .classicClimbs) }
            + importedRoutes.routes.map { row($0, .yourRoutes) }
    }
}
