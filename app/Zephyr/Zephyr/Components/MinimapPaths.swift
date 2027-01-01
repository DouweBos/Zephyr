// Components/MinimapPaths.swift
// Zephyr
//
// The minimap's world-space paths: the island's roads, its towns and each route, built once and moved into the view.

import SwiftUI
import ZephyrKit

/// The island's roads and each route as world-space paths, built once and moved into the view each frame.
@MainActor
enum MinimapPaths {
    /// Rebuilt with the world, so imported routes' roads are on it.
    static var roads: Path {
        roadsMemo.value(for: .aeolia) { world in
            var path = Path()
            for road in world.roads { path.addLines(road.samples.map { CGPoint(x: $0.x, y: $0.y) }) }
            return path
        }
    }

    private static let roadsMemo = WorldMemo<Path>()

    struct Town {
        let name: String, x: Double, y: Double, radiusM: Double
    }

    /// Aeolia's towns at their junctions, by the junction's name; hamlets drawn small.
    static let towns: [Town] = ZephyrKit.Town.aeolia.compactMap { town in
        WorldMap.aeolia.junction(town.junction).map { Town(name: $0.name, x: $0.x, y: $0.y, radiusM: max(120, town.coreM)) }
    }

    private struct Cached {
        let id: String, count: Int, path: Path
    }

    private static var cached: Cached?

    /// A free ride's road grows, so the cache keys on its length too.
    static func route(_ route: Route) -> Path {
        if let cached, cached.id == route.id, cached.count == route.points.count { return cached.path }
        var path = Path()
        // A gate cuts to another island: the line breaks there rather than crossing the sea.
        var piece: [CGPoint] = []
        for p in route.points {
            if route.portalsM.contains(where: { p.distanceM > $0 && p.distanceM <= $0 + Route.spacing }) {
                path.addLines(piece)
                piece = []
            }
            piece.append(CGPoint(x: p.x, y: p.y))
        }
        path.addLines(piece)
        if route.isLoop && route.portalsM.isEmpty { path.closeSubpath() }
        cached = Cached(id: route.id, count: route.points.count, path: path)
        return path
    }
}
