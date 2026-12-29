// Ride/RouteBuilderTiles.swift
// Zephyr
//
// The route builder map's painted tiles: fetched through the router only as the map shows them, the tiles the
// view currently wants first, painted off the main actor and the last few dozen kept.

import CoreGraphics
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class RouteBuilderTiles {
    struct Painted {
        let image: CGImage
        let places: [MapPlace]
    }

    /// Bumped as each tile lands, so the map redraws.
    private(set) var revision = 0
    /// Set once the session's tile budget is spent, for the builder to say so.
    private(set) var isOverBudget = false
    /// Set when a tile couldn't download, for the builder to say the map needs a connection.
    private(set) var isOffline = false
    @ObservationIgnored private(set) var painted: [MapTile: Painted] = [:]
    @ObservationIgnored private var wanted: [MapTile] = []
    @ObservationIgnored private var inFlight: Set<MapTile> = []
    @ObservationIgnored private var failed: Set<MapTile> = []
    @ObservationIgnored private var used: [MapTile] = []
    @ObservationIgnored private let router: RoadRouter

    /// About 80 MB of 512-pixel tiles.
    static let kept = 80
    /// Tiles painting at once; the router holds the network to four.
    static let parallel = 4

    init(router: RoadRouter) {
        self.router = router
    }

    /// The tile if it's painted; otherwise it's wanted next, replacing what an earlier view wanted.
    func want(_ tiles: [MapTile]) {
        wanted = tiles.filter { painted[$0] == nil && !failed.contains($0) }
        for tile in tiles where painted[tile] != nil {
            used.removeAll { $0 == tile }
            used.append(tile)
        }
        pump()
    }

    /// The nearest painted ancestor of a tile, up to four zooms out, to draw while it loads.
    func stand(in tile: MapTile) -> (MapTile, Painted)? {
        var t = tile
        for _ in 0..<4 where t.z > 0 {
            t = MapTile(z: t.z - 1, x: t.x / 2, y: t.y / 2)
            if let p = painted[t] { return (t, p) }
        }
        return nil
    }

    private func pump() {
        while inFlight.count < Self.parallel, let next = wanted.first(where: { !inFlight.contains($0) }) {
            wanted.removeAll { $0 == next }
            inFlight.insert(next)
            let router = router, palette = RouteBuilderMapPainter.Palette()
            Task {
                do {
                    let tile = try await router.mapTile(next)
                    let result = await Task.detached(priority: .userInitiated) {
                        RouteBuilderMapPainter.paint(tile, zoom: next.z, palette: palette)
                    }.value
                    self.isOffline = false
                    self.store(next, result.image.map { Painted(image: $0, places: result.places) })
                } catch RouteBuildError.tooManyTiles {
                    self.isOverBudget = true
                    self.store(next, nil)
                } catch {
                    if !(error is CancellationError) { self.isOffline = true }
                    self.store(next, nil)
                }
            }
        }
    }

    private func store(_ tile: MapTile, _ value: Painted?) {
        inFlight.remove(tile)
        if let value {
            painted[tile] = value
            used.append(tile)
            while used.count > Self.kept { painted.removeValue(forKey: used.removeFirst()) }
        } else {
            failed.insert(tile)
        }
        revision += 1
        pump()
    }

    /// Tiles that couldn't load are tried again, after a connection comes back.
    func retry() {
        failed = []
        isOffline = false
    }
}
