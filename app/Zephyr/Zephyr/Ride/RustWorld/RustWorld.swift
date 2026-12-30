// Ride/RustWorld/RustWorld.swift
// Zephyr
//
// The ride drawn by the Rust ride engine (ride-engine/, linked as RideEngineC) in Zephyr's own process. The engine
// builds the world from Aeolia's design round its camera and poses the ride's riders and camera itself; the app hands
// it the riders' kits and the light, and a frame is drawn into a Metal layer on every display refresh.

import Foundation
import Metal
import os
import QuartzCore
import RideEngineC
import simd
import ZephyrKit

@MainActor
final class RustWorld {
    enum Phase: Equatable {
        /// Started, not yet drawing.
        case starting
        /// Drawing into Zephyr's window.
        case engine
        /// Never started, or its world couldn't be built: the flat ride view takes over.
        case gone
    }

    private(set) var phase = Phase.starting
    /// The layer-backed view the engine draws into, shown by RustWorldSurface.
    let surface = RustWorldLayerView()
    var onSnapped: (UInt32, Bool) -> Void = { _, _ in }
    private var engine: OpaquePointer?
    /// The kits and light last handed in, so each goes again only when it changes.
    private var kits: String?
    private var lit: String?
    private var litAt = Date.distantPast
    private var lastFrame: CFTimeInterval?
    private var started = ContinuousClock.now
    private var progress: Float = 0
    private var isReady = false
    private var failures = 0
    private var timing = (frames: 0, renderMs: 0.0, intervalMs: 0.0, late: 0, worstMs: 0.0)
    private let log = Logger(subsystem: "dev.houwert.zephyr", category: "RustWorld")

    /// Ready once the tiles round the camera are in, or after this long whatever has come.
    static let readyAfter: Duration = .seconds(20)

    /// Unit tests ride without a renderer, as a Mac without Metal would.
    static var isAvailable: Bool { !LaunchOptions.hostsTests && MTLCreateSystemDefaultDevice() != nil }

    /// The bundled models, `-ZephyrWorldAssets`, or the repository's when the build sits in it.
    static var assetsDirectory: URL? {
        let fm = FileManager.default
        let candidates = [
            LaunchOptions.worldAssets,
            Bundle.main.resourceURL?.appendingPathComponent("WorldAssets"),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../../world/assets").standardizedFileURL
        ]
        return candidates.compactMap { $0 }.first { fm.fileExists(atPath: $0.appendingPathComponent("generated").path) }
    }

    var isConnected: Bool { engine != nil }

    var load: WorldLoad {
        if isReady || phase == .gone { return .ready }
        guard engine != nil, progress > 0 else { return .starting }
        return .building(min(0.99, Double(progress)))
    }

    /// Starts the engine and its world: Aeolia with its climbs' islands and `islands`, the rider's imported ones
    /// (ImportedRouteStore's files, in the order they're moored).
    func start(islands: [Data] = []) {
        guard engine == nil else { return }
        guard Self.loadDesign() else {
            log.error("No world design for the ride engine")
            phase = .gone
            return
        }
        Self.moor(islands)
        let (width, height) = surface.pixelSize
        guard let created = ride_engine_create(Unmanaged.passUnretained(surface.metalLayer).toOpaque(), width, height) else {
            log.error("The ride engine didn't start")
            phase = .gone
            return
        }
        engine = created
        var dressed = false
        if let assets = Self.assetsDirectory {
            dressed = ride_engine_load_assets(created, assets.path) == 1
        } else {
            log.info("No world assets: the riders aren't drawn")
        }
        ride_engine_build_world(created)
        started = .now
        surface.resized = { [weak self] width, height in
            guard let self, let engine = self.engine else { return }
            ride_engine_resize(engine, width, height)
        }
        // The view may have settled before the engine existed: size the surface to it now.
        let (w, h) = surface.pixelSize
        ride_engine_resize(created, w, h)
        phase = .engine
        log.info("The ride engine started at \(width)×\(height), dressed: \(dressed)")
    }

    /// Dresses the riders in `kits` (RiderKits' JSON), in place: a new look or a partner's kit swaps them. False until
    /// the engine is there to dress them.
    @discardableResult
    func dress(_ kits: String) -> Bool {
        guard let engine else { return false }
        guard kits != self.kits else { return true }
        self.kits = kits
        if ride_engine_dress(engine, kits) != 0, let message = ride_engine_last_error(engine) {
            log.error("The riders weren't dressed: \(String(cString: message), privacy: .public)")
        }
        return true
    }

    /// Lights the world for the hour and weather, when they change, at most four times a second.
    func light(_ atmosphere: Atmosphere) {
        guard let engine, Date.now.timeIntervalSince(litAt) >= 0.25 else { return }
        let json = RiderKits.atmosphere(atmosphere)
        guard json != lit else { return }
        lit = json
        litAt = .now
        ride_engine_atmosphere(engine, json)
    }

    /// Poses the ride's riders and camera `dt` after the last frame, and draws.
    func pose(_ ride: EngineRide, dt: Float, camera: RideCamera) {
        guard let engine else { return }
        ride_engine_pose(engine, ride.handle, dt, UInt8(RideCamera.allCases.firstIndex(of: camera) ?? 0))
        render()
    }

    /// The Garage's stage: you stood on `route` at `distance`, the camera `angle` radians round you, and draws.
    func showcase(_ route: String, distance: Double, angle: Float, radius: Float, height: Float, aim: Float) {
        guard let engine else { return }
        ride_engine_showcase(engine, route, distance, angle, radius, height, aim, 30)
        render()
    }

    func stop() {
        if let engine { ride_engine_destroy(engine) }
        engine = nil
        kits = nil
        lit = nil
        surface.resized = nil
        phase = .gone
    }

    private func render() {
        guard let engine else { return }
        let now = CACurrentMediaTime()
        let interval = lastFrame.map { Float((now - $0) * 1000) } ?? 0
        lastFrame = now
        let drawn = ride_engine_render(engine, interval)
        logTiming(render: (CACurrentMediaTime() - now) * 1000, interval: Double(interval))
        if drawn == 0 {
            failures = 0
        } else {
            failures += 1
            // A skipped frame (the layer resizing, the window hidden) is normal; a run of them is not.
            if failures == 600, let message = ride_engine_last_error(engine) {
                log.error("The ride engine isn't drawing: \(String(cString: message), privacy: .public)")
            }
        }
        guard !isReady else { return }
        progress = ride_engine_world_progress(engine)
        if progress < 0 {
            let message = ride_engine_last_error(engine).map { String(cString: $0) } ?? ""
            log.error("The ride engine couldn't build the world: \(message, privacy: .public)")
            stop()
        } else if progress >= 1 || started.duration(to: .now) > Self.readyAfter {
            isReady = true
            log.info("The world was ready in \(self.started.duration(to: .now), privacy: .public)")
        }
    }

    /// Every 600 frames, the mean time in the engine's render call and between frames, how many frames came over 20 ms
    /// after the last (a refresh missed at 60 Hz) and the longest gap, for measuring the world.
    private func logTiming(render: Double, interval: Double) {
        timing.frames += 1
        timing.renderMs += render
        timing.intervalMs += interval
        timing.late += interval > 20 ? 1 : 0
        timing.worstMs = max(timing.worstMs, interval)
        guard timing.frames == 600 else { return }
        let line = String(format: "%.2f ms in render, %.2f ms apart, %d over 20 ms, longest %.1f ms", timing.renderMs / 600,
                          timing.intervalMs / 600, timing.late, timing.worstMs)
        log.debug("Frames: \(line, privacy: .public)")
        timing = (0, 0, 0, 0, 0)
    }

    /// A gallery still of `moment`, drawn offscreen through the engine from the camera the moment calls for.
    func snap(_ id: UInt32, moment: RideMoment, to file: URL) {
        guard let engine, let data = try? JSONEncoder().encode(moment) else { return onSnapped(id, false) }
        let written = ride_engine_snap(engine, String(decoding: data, as: UTF8.self), UInt32(RideGallery.size.width),
                                       UInt32(RideGallery.size.height), UInt8(RideGallery.quality), file.path) == 0
        if !written, let message = ride_engine_last_error(engine) {
            log.error("A gallery still wasn't written to \(file.path, privacy: .public): \(String(cString: message), privacy: .public)")
        }
        onSnapped(id, written)
    }

    private static var designLoaded = false
    private static let worldLog = Logger(subsystem: "dev.houwert.zephyr", category: "RustWorld")

    /// Points the engine at ZephyrKit's design and climbs (ZEPHYR_AEOLIA_DESIGN's file, if set), once, and at the
    /// baked level when there is one (`levelDirectory`), unless `-ZephyrDesignWorld YES` keeps to the design.
    private static func loadDesign() -> Bool {
        if designLoaded { return true }
        guard let design = WorldResources.designURL, let climbs = WorldResources.climbsDirectory else { return false }
        designLoaded = ride_engine_load_design(design.path, climbs.path) == 0
        guard designLoaded else { return false }
        if UserDefaults.standard.bool(forKey: "ZephyrDesignWorld") {
            worldLog.info("The world draws from the design: -ZephyrDesignWorld")
        } else if let level = levelDirectory {
            let loaded = ride_engine_load_level(level.path) == 0
            worldLog.info("Baked level \(loaded ? "loaded" : "not loaded", privacy: .public) from \(level.path, privacy: .public)")
        } else {
            worldLog.info("No baked level: the world draws from the design")
        }
        return true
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

    /// The imported islands, laid end to end in one buffer and handed over by offset.
    private static func moor(_ islands: [Data]) {
        let joined = [UInt8](islands.reduce(into: Data()) { $0.append($1) })
        var lengths = islands.map(\.count)
        let offsets = lengths.reduce(into: [0]) { $0.append($0.last! + $1) }
        joined.withUnsafeBufferPointer { buffer in
            let pointers: [UnsafePointer<UInt8>?] = islands.indices.map { k in buffer.baseAddress.map { $0 + offsets[k] } }
            _ = ride_engine_moor_islands(pointers, &lengths, islands.count)
        }
    }
}
