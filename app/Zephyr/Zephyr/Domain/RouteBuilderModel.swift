// Domain/RouteBuilderModel.swift
// Zephyr
//
// The route builder: the rider's points routed along the roads one after another, the loop closed or left out and
// back, the name, the live distance, climbing and profile, and where the map looks. Build island hands the track
// to the imported routes' build.

import CoreGraphics
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class RouteBuilderModel {
    private(set) var drawn = DrawnRoute()
    private(set) var name = ""
    private(set) var camera: MapCamera
    /// The drawn line's heights every 10 m, and it as a route for the profile; empty until the terrain is in.
    private(set) var heights: [Double] = []
    private(set) var profile: Route?
    /// Legs still being routed, so clicks made meanwhile queue rather than vanish.
    private(set) var pendingLegs = 0
    private(set) var errorMessage: String?
    private(set) var searchMessage: String?

    let tiles: RouteBuilderTiles
    @ObservationIgnored private let router: RoadRouter
    @ObservationIgnored private let search: any PlaceSearching
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var heightsJob: Task<Void, Never>?

    init(router: RoadRouter, search: any PlaceSearching, center: RoadRouter.Point?) {
        self.router = router
        self.search = search
        tiles = RouteBuilderTiles(router: router)
        camera = center.map { MapCamera(lat: $0.lat, lon: $0.lon, zoom: 12) } ?? .start
    }

    convenience init(store: ImportedRouteStore, search: any PlaceSearching) {
        self.init(router: RoadRouter(source: store.tiles), search: search, center: store.lastOrigin)
    }

    var isRouting: Bool { pendingLegs > 0 }
    var lapM: Double { drawn.lapM }
    var lapGainM: Double? { heights.isEmpty ? nil : drawn.lapGainM(heights: heights) }
    var canBuild: Bool { drawn.canBuild && !isRouting }

    /// The track Build island builds, named as typed.
    var track: GPXTrack { drawn.track(name: name) }

    // MARK: - Drawing

    /// Adds a point: the first onto its nearest road, each next one along the roads from the last.
    func add(_ point: RoadRouter.Point) {
        pendingLegs += 1
        let previous = queue
        queue = Task {
            await previous?.value
            await self.route(to: point)
            self.pendingLegs -= 1
        }
    }

    /// Adds each point in turn and waits for them all, as `-ZephyrBuildRoute` draws.
    func plot(_ points: [RoadRouter.Point], shape: DrawnRoute.Shape) async {
        setShape(shape)
        for p in points { add(p) }
        await queue?.value
        await closeIfNeeded()
        await heightsJob?.value
    }

    private func route(to point: RoadRouter.Point) async {
        errorMessage = nil
        do {
            if let last = drawn.waypoints.last {
                drawn.add(try await router.route(from: last, to: point))
            } else {
                drawn.start(at: try await router.snap(point))
            }
            await closeIfNeeded()
            refreshHeights()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? IslandBuildError.offline.errorDescription
        }
    }

    func undo() {
        guard !isRouting else { return }
        drawn.undo()
        Task {
            await closeIfNeeded()
            refreshHeights()
        }
    }

    func clear() {
        guard !isRouting else { return }
        drawn.clear()
        errorMessage = nil
        refreshHeights()
    }

    func setShape(_ shape: DrawnRoute.Shape) {
        guard drawn.shape != shape else { return }
        drawn.shape = shape
        Task {
            await closeIfNeeded()
            refreshHeights()
        }
    }

    func setName(_ name: String) { self.name = name }

    func dismissError() { errorMessage = nil }

    /// A loop routes its last point back to its first.
    private func closeIfNeeded() async {
        guard drawn.needsClosing, let last = drawn.waypoints.last, let first = drawn.waypoints.first else { return }
        do {
            let leg = try await router.route(from: last, to: first)
            if drawn.waypoints.last == last { drawn.close(with: leg) }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? IslandBuildError.offline.errorDescription
        }
    }

    private func refreshHeights() {
        heightsJob?.cancel()
        let drawn = drawn, router = router
        guard drawn.legs.count >= 1 else {
            heights = []
            profile = nil
            return
        }
        heightsJob = Task {
            let points = drawn.resampled
            guard let found = try? await router.heights(points), !Task.isCancelled else { return }
            heights = found
            profile = drawn.profile(heights: found)
        }
    }

    // MARK: - The map

    func pan(by translation: CGSize, from start: MapCamera) { camera.pan(by: translation, from: start) }

    func zoom(by steps: Double, from start: MapCamera, around anchor: CGPoint? = nil, in size: CGSize) {
        camera.zoom(by: steps, from: start, around: anchor, in: size)
    }

    /// Frames the drawn route, or the given points.
    func frame(_ points: [RoadRouter.Point]? = nil, in size: CGSize) {
        if let fitted = MapCamera.fitting(points ?? drawn.line, in: size) { camera = fitted }
    }

    func find(_ query: String) async {
        searchMessage = nil
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let place = await search.place(named: query) {
            camera = MapCamera(lat: place.lat, lon: place.lon, zoom: 13)
        } else {
            searchMessage = "Couldn't find \(query)."
        }
    }
}
