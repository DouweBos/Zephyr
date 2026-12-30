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

    private static let installed: Void = RouteBook.install { load() }

    /// Makes RouteBook read the engine's library; the routes are built the first time they're asked for.
    static func install() { _ = installed }

    static var all: [Route] { install(); return RouteBook.all }
    static var aeolia: [Route] { install(); return RouteBook.aeolia }
    static var classics: [Route] { install(); return RouteBook.classics }
    static var rideable: [Route] { install(); return RouteBook.rideable }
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
            } else if let level = levelDirectory {
                let set = ride_engine_load_level(level.path) == 0
                log.info("Baked level \(set ? "loaded" : "not loaded", privacy: .public) from \(level.path, privacy: .public)")
            } else {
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
    /// room measured against the drawn junctions; any other route (free ride, imported) as the app built it.
    static func rideJSON(for route: Route) -> [String: Any] {
        guard RouteBook.all.contains(where: { $0.id == route.id }), let text = ride_engine_route(route.id, 1),
              let json = try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8)) as? [String: Any]
        else { return route.engineJSON }
        return json
    }

    private static var error: String { ride_engine_routes_error().map { String(cString: $0) } ?? "" }
}
