// Components/MinimapPaths.swift
// Zephyr
//
// The minimap's world-space paths: the engine's roads, junctions and towns, and each route, built once and moved into the view.

import SwiftUI
import ZephyrKit

/// The world's roads, junctions and towns as the engine lists them, and each route as world-space paths, built once
/// per world and moved into the view each frame.
@MainActor
enum MinimapPaths {
    /// Empty until the backdrop is painted, which fetches them off the main actor with it.
    private(set) static var roads = Path()
    private(set) static var junctions: [CGPoint] = []
    private(set) static var tunnels = Path()

    /// The engine's lines for the world the backdrop was painted for.
    static func install(_ features: EngineMinimap.Features) {
        var path = Path()
        for road in features.roads { path.addLines(road) }
        roads = path
        junctions = features.junctions
        var under = Path()
        for tunnel in features.tunnels { under.addLines(tunnel) }
        tunnels = under
        towns = features.towns.map { Town(name: $0.name, x: $0.x, y: $0.y, radiusM: $0.radiusM) }
    }

    struct Town {
        let name: String, x: Double, y: Double, radiusM: Double
    }

    /// The world's towns at their junctions, by the junction's name; hamlets drawn small.
    private(set) static var towns: [Town] = []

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
