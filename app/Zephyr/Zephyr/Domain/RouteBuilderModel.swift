// Domain/RouteBuilderModel.swift
// Zephyr
//
// The route builder: the rider's points routed along the roads one after another, moved, inserted and taken out, the
// loop closed or left out and back, the name, the live distance, climbing and profile, and where the map looks.
// Build island hands the track and its points to the imported routes' build; Edit route reopens them here.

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
    /// The point clicked last, for Delete and Remove point.
    private(set) var selected: Int?
    /// The imported route being edited, replaced once the edit builds.
    let editing: String?

    let tiles: RouteBuilderTiles
    @ObservationIgnored private let router: RoadRouter
    @ObservationIgnored private let search: any PlaceSearching
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var heightsJob: Task<Void, Never>?

    init(router: RoadRouter, search: any PlaceSearching, center: RoadRouter.Point?, editing: String? = nil) {
        self.router = router
        self.search = search
        self.editing = editing
        tiles = RouteBuilderTiles(router: router)
        camera = center.map { MapCamera(lat: $0.lat, lon: $0.lon, zoom: 12) } ?? .start
    }

    convenience init(store: ImportedRouteStore, search: any PlaceSearching) {
        self.init(router: RoadRouter(source: store.tiles), search: search, center: store.lastOrigin)
    }

    /// The builder on a built route's points, to edit it; `reopen` routes them again.
    convenience init(store: ImportedRouteStore, search: any PlaceSearching, editing route: Route, plan: DrawnRoute.Plan) {
        self.init(router: RoadRouter(source: store.tiles), search: search, center: plan.points.first, editing: route.id)
        name = plan.name ?? ""
        reopening = plan
    }

    var isRouting: Bool { pendingLegs > 0 }
    var lapM: Double { drawn.lapM }
    var lapGainM: Double? { heights.isEmpty ? nil : drawn.lapGainM(heights: heights) }
    var canBuild: Bool { drawn.canBuild && !isRouting }

    /// The track Build island builds, named as typed, and its points to reopen it by.
    var track: GPXTrack { drawn.track(name: name) }
    var plan: DrawnRoute.Plan { drawn.plan(name: name) }
    @ObservationIgnored private var reopening: DrawnRoute.Plan?

    /// Routes an edited route's points again and frames them.
    func reopen(in size: CGSize) async {
        guard let plan = reopening else { return }
        reopening = nil
        frame(plan.points, in: size)
        await plot(plan.points, shape: plan.shape)
        frame(in: size)
    }

    /// Waits for every queued edit and the heights.
    func settle() async {
        await queue?.value
        await heightsJob?.value
    }

    // MARK: - Drawing

    /// Adds a point: the first onto its nearest road, each next one along the roads from the last.
    func add(_ point: RoadRouter.Point) {
        enqueue { await self.route(to: point) }
    }

    /// Routing runs one edit after another, so clicks and drags made meanwhile queue rather than vanish.
    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        pendingLegs += 1
        let previous = queue
        queue = Task {
            await previous?.value
            await work()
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
        selected = nil
        drawn.undo()
        Task {
            await closeIfNeeded()
            refreshHeights()
        }
    }

    func clear() {
        guard !isRouting else { return }
        selected = nil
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

    // MARK: - Reshaping

    /// A point clicked or dragged within this many points of a point or the line takes it.
    static let pointHit = 14.0, lineHit = 8.0

    func select(_ index: Int?) { selected = index }

    /// Drags point `index` to `point`: it moves onto the nearest road there, the legs either side routed to it.
    func move(_ index: Int, to point: RoadRouter.Point) {
        selected = index
        enqueue { await self.edit { drawn, router in
            let w = drawn.waypoints
            guard w.indices.contains(index) else { return }
            let arriving = index > 0 ? try await router.route(from: w[index - 1], to: point) : nil
            var start = arriving?.points.last ?? point
            if arriving == nil { start = try await router.snap(point) }
            let leaving = index < w.count - 1 ? try await router.route(from: start, to: w[index + 1]) : nil
            drawn.move(index, to: start, arriving: arriving, leaving: leaving)
        } }
    }

    /// A click on the line: a new point there, between the leg's two (on a loop's way back, after the last).
    func insert(_ point: RoadRouter.Point, onLeg leg: Int) {
        enqueue { await self.edit { drawn, router in
            let w = drawn.waypoints
            guard leg < w.count, leg < drawn.legs.count || drawn.closing != nil else { return }
            let next = leg + 1 < w.count ? w[leg + 1] : w[0]
            let arriving = try await router.route(from: w[leg], to: point)
            let leaving = try await router.route(from: arriving.points.last ?? point, to: next)
            drawn.insert(at: leg + 1, arriving: arriving, leaving: leaving)
        } }
        selected = leg + 1
    }

    /// What a drag starting under the pointer takes hold of: a point to move, the line to pull a new point out of,
    /// or the map to pan.
    enum Hold: Equatable { case point(Int), line(Int), map }

    func hold(at location: CGPoint, in size: CGSize) -> Hold {
        if let k = waypoint(at: location, in: size) { return .point(k) }
        if let leg = leg(at: location, in: size) { return .line(leg) }
        return .map
    }

    /// The line dragged from leg `leg` and let go at `point`: a new point pulls out of it there, as Komoot does.
    func pullLine(_ leg: Int, to point: RoadRouter.Point) {
        insert(point, onLeg: leg)
    }

    /// The two points either side of leg `leg` (the last and first for a loop's way back), to draw the line pulled.
    func ends(ofLeg leg: Int) -> (RoadRouter.Point, RoadRouter.Point)? {
        let w = drawn.waypoints
        guard w.indices.contains(leg) else { return nil }
        return (w[leg], leg + 1 < w.count ? w[leg + 1] : w[0])
    }

    /// Takes a point out, its neighbours joined along the roads.
    func remove(_ index: Int) {
        selected = nil
        enqueue { await self.edit { drawn, router in
            let w = drawn.waypoints
            guard w.indices.contains(index) else { return }
            let interior = index > 0 && index < w.count - 1
            drawn.remove(index, joining: interior ? try await router.route(from: w[index - 1], to: w[index + 1]) : nil)
        } }
    }

    func removeSelected() {
        if let selected { remove(selected) }
    }

    /// Runs an edit on a copy, kept only if every leg routes; then the loop closes again and the heights follow.
    private func edit(_ change: (inout DrawnRoute, RoadRouter) async throws -> Void) async {
        errorMessage = nil
        var copy = drawn
        do {
            try await change(&copy, router)
            drawn = copy
            await closeIfNeeded()
            refreshHeights()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? IslandBuildError.offline.errorDescription
        }
    }

    /// The point under a click, if any, nearest first.
    func waypoint(at location: CGPoint, in size: CGSize) -> Int? {
        drawn.waypoints.indices.map { ($0, distance(location, camera.point(drawn.waypoints[$0], in: size))) }
            .filter { $0.1 <= Self.pointHit }.min { $0.1 < $1.1 }?.0
    }

    /// The leg under a click, if any (`legs.count` for a loop's way back).
    func leg(at location: CGPoint, in size: CGSize) -> Int? {
        let ridden = drawn.legs + [drawn.closing].compactMap { $0 }
        return ridden.indices.map { k -> (Int, Double) in
            let pts = ridden[k].points.map { camera.point($0, in: size) }
            return (k, zip(pts, pts.dropFirst()).map { Self.distance(location, from: $0.0, to: $0.1) }.min() ?? .infinity)
        }.filter { $0.1 <= Self.lineHit }.min { $0.1 < $1.1 }?.0
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

    static func distance(_ p: CGPoint, from a: CGPoint, to b: CGPoint) -> Double {
        let ex = b.x - a.x, ey = b.y - a.y, l2 = ex * ex + ey * ey
        let t = l2 > 0 ? min(1, max(0, ((p.x - a.x) * ex + (p.y - a.y) * ey) / l2)) : 0
        return hypot(p.x - a.x - ex * t, p.y - a.y - ey * t)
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
