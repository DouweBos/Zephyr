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
    /// The engine opening off the main thread.
    private var opening: Task<Void, Never>?
    /// The kits and light last handed in, so each goes again only when it changes.
    private var kits: String?
    private var lit: String?
    private var litAt = Date.distantPast
    private var lastFrame: CFTimeInterval?
    private var quality = RideQuality.full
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

    /// Starts the engine and its world off the main thread: Aeolia with its climbs' islands and `islands`, the rider's
    /// imported ones (ImportedRouteStore's files, in the order they're moored), its riders dressed in `kits`. The world
    /// stays `starting` (the loading card's cover) until the engine is there.
    func start(islands: [Data] = [], kits: String? = nil) {
        guard engine == nil, opening == nil, phase == .starting else { return }
        let (width, height) = surface.pixelSize
        let layer = OpeningLayer(layer: surface.metalLayer)
        let assets = Self.assetsDirectory?.path
        opening = Task { [weak self] in
            let opened = await Task.detached(priority: .userInitiated) {
                Self.open(layer, width: width, height: height, islands: islands, assets: assets, kits: kits)
            }.value
            guard let self else {
                if let engine = opened.engine { ride_engine_destroy(engine.pointer) }
                return
            }
            self.opened(opened, kits: kits)
        }
    }

    /// Decodes the world's pictures and loads the design off the main thread, once a launch, so the first ride and the
    /// Garage find them ready.
    static func prepare() {
        guard !LaunchOptions.hostsTests, let assets = assetsDirectory?.path else { return }
        Task.detached(priority: .utility) {
            _ = EngineRoutes.loadDesign()
            ride_engine_prepare_assets(assets)
        }
    }

    private func opened(_ opened: Opened, kits: String?) {
        opening = nil
        guard let created = opened.engine?.pointer else {
            log.error("\(opened.failure ?? "The ride engine didn't start", privacy: .public)")
            phase = .gone
            return
        }
        // Stopped while it opened: the ride or the Garage has closed.
        guard phase == .starting else { return ride_engine_destroy(created) }
        engine = created
        ride_engine_set_quality(created, quality.rawValue)
        self.kits = kits
        started = .now
        surface.resized = { [weak self] width, height in
            guard let self, let engine = self.engine else { return }
            ride_engine_resize(engine, width, height)
        }
        // The view may have settled while the engine opened: size the surface to it now.
        let (w, h) = surface.pixelSize
        ride_engine_resize(created, w, h)
        phase = .engine
        log.info("The ride engine started in \(opened.took, privacy: .public), dressed: \(opened.dressed)")
    }

    /// Creates, dresses and starts building the engine, off the main thread: the C calls may come from any thread, one
    /// at a time.
    nonisolated private static func open(_ layer: OpeningLayer, width: UInt32, height: UInt32, islands: [Data], assets: String?,
                                         kits: String?) -> Opened {
        let began = ContinuousClock.now
        guard EngineRoutes.loadDesign() else { return Opened(failure: "No world design for the ride engine") }
        moor(islands)
        // Configuring the layer off the main thread: its changes go in this thread's own transaction.
        CATransaction.begin()
        let created = ride_engine_create(Unmanaged.passUnretained(layer.layer).toOpaque(), width, height)
        CATransaction.commit()
        guard let created else { return Opened(failure: "The ride engine didn't start") }
        let dressed = assets.map { ride_engine_load_assets(created, $0) == 1 } ?? false
        ride_engine_build_world(created)
        if let kits, ride_engine_dress(created, kits) != 0, let message = ride_engine_last_error(created) {
            Logger(subsystem: "dev.houwert.zephyr", category: "RustWorld")
                .error("The riders weren't dressed: \(String(cString: message), privacy: .public)")
        }
        return Opened(engine: EnginePointer(pointer: created), dressed: dressed, took: began.duration(to: .now))
    }

    /// Dresses the riders in `kits` (RiderKits' JSON), in place: a new look swaps them. False until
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

    /// Poses the ride's riders and camera `dt` after the last frame, and draws; you as that frame drew you.
    @discardableResult
    func pose(_ ride: EngineRide, dt: Float, camera: RideCamera) -> RideShown? {
        guard let engine else { return nil }
        var shown = [Double](repeating: .nan, count: 5)
        ride_engine_pose(engine, ride.handle, dt, UInt8(RideCamera.allCases.firstIndex(of: camera) ?? 0), &shown)
        render()
        guard !shown[0].isNaN else { return nil }
        return RideShown(distance: shown[0], x: shown[1], y: shown[2], heading: shown[3], side: Int(shown[4]))
    }

    /// The Garage's stage: you stood on `route` at `distance`, the camera `angle` radians round you, and draws.
    func showcase(_ route: String, distance: Double, angle: Float, radius: Float, height: Float, aim: Float) {
        guard let engine else { return }
        ride_engine_showcase(engine, route, distance, angle, radius, height, aim, 30)
        render()
    }

    /// The render tier from the next frame; kept for an engine still opening.
    func setQuality(_ quality: RideQuality) {
        self.quality = quality
        if let engine { ride_engine_set_quality(engine, quality.rawValue) }
    }

    func stop() {
        // An engine still opening is destroyed once it's there (`opened`).
        opening = nil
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

    /// The imported islands, laid end to end in one buffer and handed over by offset.
    nonisolated private static func moor(_ islands: [Data]) {
        let joined = [UInt8](islands.reduce(into: Data()) { $0.append($1) })
        var lengths = islands.map(\.count)
        let offsets = lengths.reduce(into: [0]) { $0.append($0.last! + $1) }
        joined.withUnsafeBufferPointer { buffer in
            let pointers: [UnsafePointer<UInt8>?] = islands.indices.map { k in buffer.baseAddress.map { $0 + offsets[k] } }
            _ = ride_engine_moor_islands(pointers, &lengths, islands.count)
        }
    }
}

/// You as the world's last frame drew you: how far along, where and which way on the map, and how many of the route's
/// gates you're past, the island the camera shows, so the map switches in the same frame.
struct RideShown: Equatable, Sendable {
    let distance: Double, x: Double, y: Double, heading: Double
    let side: Int
}

/// What opening the engine off the main thread came to.
private struct Opened: Sendable {
    var engine: EnginePointer?
    var dressed = false
    var took: Duration = .zero
    var failure: String?
}

/// The engine handed from the thread that opened it to the main actor; only one thread calls it at a time.
private struct EnginePointer: @unchecked Sendable {
    let pointer: OpaquePointer
}

/// The surface's layer, configured by the engine as it opens; the surface keeps it while the world shows.
private struct OpeningLayer: @unchecked Sendable {
    let layer: CAMetalLayer
}
