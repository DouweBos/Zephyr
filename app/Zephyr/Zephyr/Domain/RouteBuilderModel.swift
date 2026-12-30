// Domain/RouteBuilderModel.swift
// Zephyr
//
// The route builder: the rider's points routed along the roads one after another, moved, inserted and taken out, the
// loop closed or left out and back, the name, the live distance, climbing and profile, and where the map looks.
// The drawing, its routing and heights are the engine's (EngineRouteBuilder); Build island hands it to the imported
// routes' build, and Edit route reopens its points here.

import CoreGraphics
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class RouteBuilderModel {
    private(set) var drawn = DrawnState()
    private(set) var name = ""
    private(set) var camera: MapCamera
    /// The drawn line's heights every 10 m, its climbing over a lap, and it as a route for the profile; empty until the
    /// terrain is in.
    private(set) var heights: [Double] = []
    private(set) var lapGainM: Double?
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
    /// The engine's drawing, which Build island builds.
    @ObservationIgnored let engine: EngineRouteBuilder
    @ObservationIgnored private let search: any PlaceSearching
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var heightsJob: Task<Void, Never>?

    init(engine: EngineRouteBuilder, search: any PlaceSearching, center: GeoPoint?, editing: String? = nil) {
        self.engine = engine
        self.search = search
        self.editing = editing
        tiles = RouteBuilderTiles(builder: engine)
        camera = center.map { MapCamera(lat: $0.lat, lon: $0.lon, zoom: 12) } ?? .start
    }

    convenience init(store: ImportedRouteStore, search: any PlaceSearching) {
        self.init(engine: EngineRouteBuilder(imports: store.imports), search: search, center: store.lastOrigin)
    }

    /// The builder on a built route's points, to edit it; `reopen` routes them again.
    convenience init(store: ImportedRouteStore, search: any PlaceSearching, editing route: Route, plan: RoutePlan) {
        self.init(engine: EngineRouteBuilder(imports: store.imports), search: search, center: plan.points.first, editing: route.id)
        name = plan.name ?? ""
        reopening = plan
    }

    var isRouting: Bool { pendingLegs > 0 }
    var lapM: Double { drawn.lapM }
    var canBuild: Bool { drawn.canBuild && !isRouting }
    @ObservationIgnored private var reopening: RoutePlan?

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
    func add(_ point: GeoPoint) {
        enqueue { await self.edit(["op": "add", "point": point.pair]) }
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
    func plot(_ points: [GeoPoint], shape: RouteShape) async {
        setShape(shape)
        for p in points { add(p) }
        await queue?.value
        await heightsJob?.value
    }

    func undo() {
        guard !isRouting else { return }
        selected = nil
        enqueue { await self.edit(["op": "undo"]) }
    }

    func clear() {
        guard !isRouting else { return }
        selected = nil
        errorMessage = nil
        enqueue { await self.edit(["op": "clear"]) }
    }

    func setShape(_ shape: RouteShape) {
        guard drawn.shape != shape else { return }
        drawn.shape = shape
        enqueue { await self.edit(["op": "shape", "shape": shape.rawValue]) }
    }

    func setName(_ name: String) { self.name = name }

    func dismissError() { errorMessage = nil }

    /// Heights follow each edit; an older edit's never land over a newer one's.
    private func refreshHeights() {
        heightsJob?.cancel()
        guard drawn.legs.count >= 1 else {
            heights = []
            lapGainM = nil
            profile = nil
            return
        }
        let engine = engine
        heightsJob = Task {
            guard let found = try? await engine.heights(), !Task.isCancelled else { return }
            heights = found.heights
            lapGainM = found.heights.isEmpty ? nil : found.lapGainM
            profile = found.profile
        }
    }

    // MARK: - Reshaping

    /// A point clicked or dragged within this many points of a point or the line takes it.
    static let pointHit = 14.0, lineHit = 8.0

    func select(_ index: Int?) { selected = index }

    /// Drags point `index` to `point`: it moves onto the nearest road there, the legs either side routed to it.
    func move(_ index: Int, to point: GeoPoint) {
        selected = index
        enqueue { await self.edit(["op": "move", "index": index, "point": point.pair]) }
    }

    /// A click on the line: a new point there, between the leg's two (on a loop's way back, after the last).
    func insert(_ point: GeoPoint, onLeg leg: Int) {
        enqueue { await self.edit(["op": "insert", "leg": leg, "point": point.pair]) }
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
    func pullLine(_ leg: Int, to point: GeoPoint) {
        insert(point, onLeg: leg)
    }

    /// The two points either side of leg `leg` (the last and first for a loop's way back), to draw the line pulled.
    func ends(ofLeg leg: Int) -> (GeoPoint, GeoPoint)? {
        let w = drawn.waypoints
        guard w.indices.contains(leg) else { return nil }
        return (w[leg], leg + 1 < w.count ? w[leg + 1] : w[0])
    }

    /// Takes a point out, its neighbours joined along the roads.
    func remove(_ index: Int) {
        selected = nil
        enqueue { await self.edit(["op": "remove", "index": index]) }
    }

    func removeSelected() {
        if let selected { remove(selected) }
    }

    /// An edit in the engine, kept only if every leg routes; then the loop closes again and the heights follow.
    private func edit(_ op: [String: Any]) async {
        errorMessage = nil
        do {
            let (state, error) = try await engine.edit(op)
            drawn = state
            errorMessage = error
            refreshHeights()
        } catch let error as EngineImportError where error.isCancelled {
            return
        } catch {
            errorMessage = error.localizedDescription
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
            let pts = ridden[k].map { camera.point($0, in: size) }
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
    func frame(_ points: [GeoPoint]? = nil, in size: CGSize) {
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
