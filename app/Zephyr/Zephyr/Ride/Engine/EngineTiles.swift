// Ride/Engine/EngineTiles.swift
// Zephyr
//
// The level streamed as world tiles (ride_tiles_*, spec/composites/world-tiles.md): the engine decides which files
// it wants by hash and keeps the cache; this carries its fetches to the server (or the mock, or a local backend),
// hands it the server's manifest, and keeps which routes can be offered offline.

import Foundation
import Observation
import OSLog
import RideEngineC
import Synchronization
import ZephyrKit

/// What the route lists read to offer only what can be ridden: observed, so they change as the answer comes in.
@MainActor @Observable
final class WorldTilesStatus {
    fileprivate(set) var streaming = false
    fileprivate(set) var online = true
    /// The library routes whose every file is on the device; nil until worked out.
    fileprivate(set) var onDevice: Set<String>?

    /// Online every route is offered; offline only those whose tiles are all here (imported ones are files of their own).
    func isOffered(_ route: Route) -> Bool {
        !streaming || online || !RouteBook.all.contains { $0.id == route.id } || onDevice?.contains(route.id) == true
    }
}

nonisolated enum EngineTiles {
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "EngineTiles")
    @MainActor static let status = WorldTilesStatus()
    /// What the route lists offer by: whether the level streams, the server answers, and which routes are here.
    private struct Availability {
        var streaming = false
        var online = true
        var onDevice: Set<String>?
    }

    /// The same answer for callers off the main actor (RouteBook's offered routes).
    private static let mirror = Mutex(Availability())
    private static let etag = Mutex<String?>(nil)
    private static let pumping = Mutex(false)

    // MARK: Launch flags

    /// The mock serves the tiles, and so do tests, which never reach the network.
    private static var mocked: Bool {
        UserDefaults.standard.bool(forKey: "ZephyrMock") || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// `-ZephyrWorldServer <url>` (Debug): the manifest and tiles from that server (`http://localhost:8787` for
    /// `npm run dev:backend`), whatever else is mocked.
    static var worldServer: URL? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "ZephyrWorldServer").flatMap(URL.init(string:))
        #else
        nil
        #endif
    }

    /// `-ZephyrWorldBundle NO` (Debug): no bundled level, so every file comes from the cache or the server.
    static var usesBundle: Bool {
        #if DEBUG
        UserDefaults.standard.object(forKey: "ZephyrWorldBundle") == nil || UserDefaults.standard.bool(forKey: "ZephyrWorldBundle")
        #else
        true
        #endif
    }

    /// `-ZephyrWorldCache <path>` keeps the tiles there; the mock keeps them in a temporary folder, the apps in Caches.
    static var cacheDirectory: URL {
        if let path = UserDefaults.standard.string(forKey: "ZephyrWorldCache") { return URL(fileURLWithPath: path, isDirectory: true) }
        if mocked {
            return FileManager.default.temporaryDirectory.appendingPathComponent("ZephyrWorldTiles-mock", isDirectory: true)
        }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("Zephyr/WorldTiles", isDirectory: true)
    }

    /// Where the manifest and tiles come from: the flag's server, the mock, or the Worker. Tiles are public.
    private static var baseURL: URL {
        if let server = worldServer { return server }
        if mocked { return URL(string: "https://zephyr.invalid")! }
        let base = (Bundle.main.object(forInfoDictionaryKey: "ZephyrAPIBaseURL") as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        return base ?? URL(string: "https://zephyr.houwert.dev")!
    }

    /// As many connections as the pump has slots, so an HTTP/1.1 server (a local one) carries them all at once, as the
    /// Worker's HTTP/2 does on one.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 16
        return URLSession(configuration: config)
    }()

    #if DEBUG
    /// Tests: the mock's tiles fail as offline, leaving the rest of the mock (which other suites use meanwhile) online.
    static let tilesOfflineForTests = Mutex(false)
    #endif

    private static var mockTilesOffline: Bool {
        #if DEBUG
        if tilesOfflineForTests.withLock({ $0 }) { return true }
        #endif
        return UserDefaults.standard.bool(forKey: "ZephyrMockOffline")
    }

    /// One GET, answered through a callback on a queue of its own: never Swift's cooperative pool, whose threads the
    /// engine's build threads may be waiting on for these very files. Nil status when it couldn't be made.
    private static func get(_ path: String, etag: String? = nil, _ done: @escaping @Sendable (Data, Int?, String?) -> Void) {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if mocked && worldServer == nil {
            guard !mockTilesOffline, let (data, response) = MockWorldTiles.shared.answer(request) else {
                return done(Data(), nil, nil)
            }
            return done(data, response.statusCode, response.value(forHTTPHeaderField: "ETag"))
        }
        session.dataTask(with: request) { data, response, _ in
            let http = response as? HTTPURLResponse
            done(data ?? Data(), http?.statusCode, http?.value(forHTTPHeaderField: "ETag"))
        }.resume()
    }

    // MARK: Streaming

    /// Points the engine's tile source at the cache and `bundle` (unless `-ZephyrWorldBundle NO`) and starts carrying
    /// its fetches. The mock and a `-ZephyrWorldServer` answer the manifest before this returns, so the first world
    /// already streams; the Worker's comes in behind, the bundle serving until then.
    static func configure(bundle: URL?) {
        let cache = cacheDirectory
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let bundled = usesBundle ? bundle : nil
        let cached = bundled.map { ride_tiles_configure(cache.path, $0.path) } ?? ride_tiles_configure(cache.path, nil)
        startPump()
        if worldServer != nil || mocked {
            let done = DispatchSemaphore(value: 0)
            askManifest { done.signal() }
            _ = done.wait(timeout: .now() + 10)
            Task.detached(priority: .utility) { await refreshAvailability() }
        } else {
            Task.detached(priority: .utility) { await refreshManifest() }
        }
        let bundleName = bundled?.path ?? "none"
        log.info("World tiles: cache \(cache.path, privacy: .public), bundle \(bundleName, privacy: .public), cached manifest \(cached == 1)")
    }

    /// Asks the server for its manifest (a 304 when it's unchanged) and hands a new one to the engine: worlds built
    /// from now on stream through it, a running ride keeping its own. Offline, the cached one stays.
    private static func askManifest(_ finished: @escaping @Sendable () -> Void) {
        // The tag only while the engine holds the manifest it names (a reconfigured source starts without one).
        let tag = ride_tiles_manifest_version() >= 0 ? etag.withLock { $0 } : nil
        get("api/world/manifest", etag: tag) { data, status, newTag in
            switch status {
            case 200:
                let set = ride_tiles_set_manifest(String(bytes: data, encoding: .utf8) ?? "")
                etag.withLock { $0 = newTag }
                log.info("World manifest from the server\(set == 1 ? ", now current" : "", privacy: .public)")
                ride_tiles_set_online(1)
            case .some:
                // 304, or no world published yet: the bundle stays the level.
                ride_tiles_set_online(1)
            case nil:
                log.info("World manifest unreachable")
                ride_tiles_set_online(0)
            }
            finished()
        }
    }

    /// `askManifest`, then which routes are on the device.
    static func refreshManifest() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in askManifest { done.resume() } }
        await refreshAvailability()
    }

    /// Whether a manifest is current, so worlds stream.
    static var isStreaming: Bool { ride_tiles_manifest_version() >= 0 }

    /// Works out which routes are on the device (seconds the first time for a manifest) and tells the lists.
    static func refreshAvailability() async {
        let streaming = isStreaming, online = ride_tiles_is_online() == 1
        let onDevice: Set<String>? = streaming ? await Task.detached(priority: .utility) {
            ride_tiles_routes_on_device().flatMap { text in
                (try? JSONDecoder().decode([String].self, from: Data(String(cString: text).utf8))).map(Set.init)
            }
        }.value : nil
        mirror.withLock { $0 = Availability(streaming: streaming, online: online, onDevice: onDevice) }
        await MainActor.run {
            status.streaming = streaming
            status.online = online
            status.onDevice = onDevice
        }
    }

    /// For RouteBook's offered routes off the main actor: the same rule as `WorldTilesStatus.isOffered`.
    static func isOffered(_ id: String) -> Bool {
        let m = mirror.withLock { $0 }
        return !m.streaming || m.online || m.onDevice?.contains(id) == true
    }

    /// Whether picking `route` may have to fetch tiles first: a library route not known to be on the device. Asks the
    /// engine whether it streams, since `-ZephyrRoute` picks before the first availability is worked out.
    static func mayNeedFetch(_ route: Route) -> Bool {
        let onDevice = mirror.withLock { $0.onDevice }
        return isStreaming && RouteBook.all.contains { $0.id == route.id } && onDevice?.contains(route.id) != true
    }

    /// Fetches every file a ride on `route` wants, silently, while Zephyr Ride's loading card shows; true once
    /// they're all on the device.
    static func fetch(_ route: Route) async -> Bool {
        await refreshManifest()
        let job = ride_tiles_prefetch_route(route.id)
        guard job != 0 else { return true }
        defer { ride_tiles_prefetch_end(job) }
        let started = ContinuousClock.now
        while !Task.isCancelled {
            let text = ride_tiles_prefetch_status(job).map { String(cString: $0) } ?? "{}"
            let s = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
            if s["done"] as? Bool == true {
                let total = s["total"] as? Int ?? 0
                log.info("Route \(route.id, privacy: .public)'s \(total) files on the device in \(started.duration(to: .now), privacy: .public)")
                await refreshAvailability()
                return true
            }
            if let failed = s["failed"] as? String {
                log.error("Route \(route.id, privacy: .public)'s tiles didn't come: \(failed, privacy: .public)")
                await refreshAvailability()
                return false
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    // MARK: The pump

    private static func startPump() {
        guard pumping.withLock({ started in defer { started = true }; return !started }) else { return }
        let thread = Thread { pump() }
        thread.name = "Zephyr world tiles"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// Carries the engine's fetches (files and packs), a few at a time, for as long as the app runs.
    private static func pump() {
        let slots = DispatchSemaphore(value: 16)
        while true {
            guard let text = ride_tiles_next(250) else { continue }
            guard let fetch = (try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8))) as? [String: Any],
                  let id = (fetch["id"] as? NSNumber)?.uint64Value, let path = fetch["path"] as? String else { continue }
            slots.wait()
            get(path) { data, status, _ in
                defer { slots.signal() }
                data.withUnsafeBytes { ride_tiles_respond(id, Int32(status ?? 0), $0.bindMemory(to: UInt8.self).baseAddress, data.count) }
                // Against what the lists last heard: answers overlap, so one that left it as it began may still flip it.
                let online = ride_tiles_is_online() == 1
                guard mirror.withLock({ m in defer { m.online = online }; return m.online != online }) else { return }
                log.info("World tiles \(online ? "online" : "offline", privacy: .public)")
                Task.detached { await refreshAvailability() }
            }
        }
    }

    #if DEBUG
    /// Tests: which routes are offered, as if the answers had come in.
    @MainActor static func setAvailability(streaming: Bool, online: Bool, onDevice: Set<String>?) {
        mirror.withLock { $0 = Availability(streaming: streaming, online: online, onDevice: onDevice) }
        status.streaming = streaming
        status.online = online
        status.onDevice = onDevice
    }
    #endif
}
