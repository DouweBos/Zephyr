// Ride/Engine/EngineRoutes.swift
// Zephyr
//
// Zephyr Ride's route library from the ride engine: the loaded level's routes (ride_engine_routes), each built by the
// engine, installed as ZephyrKit's RouteBook so events, badges and the companion read the same routes.

import Foundation
import OSLog
import RideEngineC
import Synchronization
import ZephyrKit

nonisolated enum EngineRoutes {
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "EngineRoutes")
    private static let designLoaded = Mutex(false)

    private static let installed: Void = {
        RouteBook.install { load() }
        RouteBook.installOffered { EngineTiles.isOffered($0) }
    }()

    /// Makes RouteBook read the engine's library; the routes are built the first time they're asked for.
    static func install() { _ = installed }

    static var all: [Route] { install(); return RouteBook.all }
    static var aeolia: [Route] { install(); return RouteBook.aeolia }
    static var classics: [Route] { install(); return RouteBook.classics }
    static var rideable: [Route] { install(); return RouteBook.rideable }
    /// The routes that can be ridden now: offline, only those whose world tiles are on the device.
    static var offered: [Route] { install(); return RouteBook.offered }
    static func route(id: String) -> Route? { install(); return RouteBook.route(id: id) }

    /// Points the engine at ZephyrKit's design and climbs (ZEPHYR_AEOLIA_DESIGN's file, if set), once, and at the
    /// baked level when there is one (`levelDirectory`), unless `-ZephyrDesignWorld YES` keeps to the design.
    static func loadDesign() -> Bool {
        designLoaded.withLock { loaded in
            if loaded { return true }
            guard let design = WorldResources.designURL, let climbs = WorldResources.climbsDirectory else { return false }
            loaded = ride_engine_load_design(design.path, climbs.path) == 0
            guard loaded else { return false }
            if UserDefaults.standard.bool(forKey: "ZephyrDesignWorld") {
                log.info("The world draws from the design: -ZephyrDesignWorld")
                return true
            }
            let level = levelDirectory
            // The level streams by hash once the server has a manifest; the bundle answers until then and after.
            if ProcessInfo.processInfo.environment["ZEPHYR_AEOLIA_DESIGN"] == nil {
                EngineTiles.configure(bundle: level)
            }
            if let level, EngineTiles.usesBundle {
                let set = ride_engine_load_level(level.path) == 0
                log.info("Baked level \(set ? "loaded" : "not loaded", privacy: .public) from \(level.path, privacy: .public)")
            } else if !EngineTiles.isStreaming {
                log.info("No baked level: the world draws from the design")
            }
            return true
        }
    }

    /// `ZEPHYR_AEOLIA_LEVEL`'s folder, else the bundled level (Release, or `ZEPHYR_BUNDLE_WORLD`), else the
    /// repository's in Debug. None while `ZEPHYR_AEOLIA_DESIGN` names another design, whose level it isn't.
    private static var levelDirectory: URL? {
        let environment = ProcessInfo.processInfo.environment
        if environment["ZEPHYR_AEOLIA_LEVEL"] != nil || environment["ZEPHYR_AEOLIA_DESIGN"] != nil {
            return WorldResources.levelDirectory
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("WorldLevel/aeolia"),
           FileManager.default.fileExists(atPath: bundled.appendingPathComponent("level.json").path) {
            return bundled
        }
        #if DEBUG
        return WorldResources.levelDirectory
        #else
        return nil
        #endif
    }

    /// Summit Isle's climbs in their gates' order as the engine lists them (`ride_engine_climbs`): the lobby's list
    /// until the server answers, and offline.
    static func climbs() -> [WorldClimb] {
        guard loadDesign(), let listed = ride_engine_climbs() else { return [] }
        return (try? JSONDecoder().decode([WorldClimb].self, from: Data(String(cString: listed).utf8))) ?? []
    }

    /// The library in its order, each route as the engine built it.
    static func load() -> [Route] {
        guard loadDesign() else {
            log.error("No world design for the route library")
            return []
        }
        guard let listed = ride_engine_routes() else {
            log.error("The engine listed no routes: \(error, privacy: .public)")
            return []
        }
        let summaries = (try? JSONSerialization.jsonObject(with: Data(String(cString: listed).utf8))) as? [[String: Any]] ?? []
        return summaries.compactMap { $0["id"] as? String }.compactMap { id in
            guard let text = ride_engine_route(id, 0), let route = Route(engineJSON: Data(String(cString: text).utf8)) else {
                log.error("The engine didn't build route \(id, privacy: .public): \(error, privacy: .public)")
                return nil
            }
            return route
        }
    }

    /// The route as a ride hands it to the engine: a library route as the engine builds it for riding, its riders'
    /// room measured against the drawn junctions, kept as the engine's text; any other route (free ride, imported) as
    /// the app built it. Measures here when `prepareRide` hasn't, so callers on the main actor prepare first.
    static func rideJSON(for route: Route) -> Any {
        guard isLibrary(route), let text = rideText(id: route.id) else { return route.engineJSON }
        return RawJSON(text: text)
    }

    /// Whether `rideJSON` answers at once: the route's room is measured, or it needs none.
    static func isRideReady(_ route: Route) -> Bool {
        !isLibrary(route) || rideTexts.withLock { $0.done[route.id] != nil }
    }

    /// Measures the route's room on a background thread, at most once however many ask.
    static func prepareRide(_ route: Route) async {
        guard !isRideReady(route) else { return }
        _ = await measuring(route.id, priority: .userInitiated).value
    }

    /// Starts measuring a route the rider may ride next (the route detail's), so Start doesn't wait for it.
    static func prewarm(_ route: Route?) {
        guard let route, !isRideReady(route) else { return }
        _ = measuring(route.id, priority: .utility)
    }

    private static let rideTexts = Mutex<(done: [String: String], measuring: [String: Task<String?, Never>])>(([:], [:]))

    private static func isLibrary(_ route: Route) -> Bool { RouteBook.all.contains { $0.id == route.id } }

    private static func measuring(_ id: String, priority: TaskPriority) -> Task<String?, Never> {
        rideTexts.withLock { texts in
            if let task = texts.measuring[id] { return task }
            let task = Task.detached(priority: priority) { rideText(id: id) }
            texts.measuring[id] = task
            return task
        }
    }

    /// The engine's string is copied at once: it lives only until this thread's next route call.
    private static func rideText(id: String) -> String? {
        if let text = rideTexts.withLock({ $0.done[id] }) { return text }
        let started = ContinuousClock.now
        guard let measured = ride_engine_route(id, 1) else {
            log.error("The engine didn't measure route \(id, privacy: .public) for riding: \(error, privacy: .public)")
            return nil
        }
        let text = String(cString: measured)
        let thread = Thread.isMainThread ? "main" : "background"
        log.info("Measured \(id, privacy: .public) for riding in \(started.duration(to: .now), privacy: .public) (\(thread, privacy: .public))")
        rideTexts.withLock { $0.done[id] = text }
        return text
    }

    /// JSON spliced into a ride's setup as it stands: a route's 1 m track is slow to parse and rewrite on the main thread.
    struct RawJSON {
        let text: String
    }

    private static var error: String { ride_engine_routes_error().map { String(cString: $0) } ?? "" }
}
