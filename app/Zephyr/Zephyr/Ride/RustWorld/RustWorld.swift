// Ride/RustWorld/RustWorld.swift
// Zephyr
//
// The ride drawn by the Rust ride engine (ride-engine/, linked as RideEngineC) in Zephyr's own process: the same
// WorldLink stream Zephyr World reads, fed straight in, and a frame drawn into a Metal layer on every display refresh.

#if os(macOS)
import Foundation
import Metal
import os
import QuartzCore
import RideEngineC
import simd

@MainActor
final class RustWorld: WorldRenderer {
    private(set) var phase = ZephyrWorld.Phase.starting
    /// The layer-backed view the engine draws into, shown by RustWorldSurface.
    let surface = RustWorldLayerView()
    var onSnapped: (UInt32, Bool) -> Void = { _, _ in }
    private var engine: OpaquePointer?
    private var streamer: WorldLinkStreamer?
    private var lastFrame: CFTimeInterval?
    private var started = ContinuousClock.now
    private var isReady = false
    private var failures = 0
    private let log = Logger(subsystem: "dev.houwert.zephyr", category: "RustWorld")

    /// Ready once the tiles round the rider are in, or after this long whatever has come.
    static let readyAfter: Duration = .seconds(20)

    /// Unit tests ride without a renderer, as a Mac without Metal would.
    static var isAvailable: Bool { !LaunchOptions.hostsTests && MTLCreateSystemDefaultDevice() != nil }

    /// The bundled models, `-ZephyrWorldAssets`, or the repository's when the build sits in it.
    static var assetsDirectory: URL? {
        let fm = FileManager.default
        let candidates = [
            LaunchOptions.worldAssets,
            Bundle.main.resourceURL?.appendingPathComponent("WorldAssets"),
            LaunchOptions.worldProject?.appendingPathComponent("assets"),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../../world/assets").standardizedFileURL
        ]
        return candidates.compactMap { $0 }.first { fm.fileExists(atPath: $0.appendingPathComponent("generated").path) }
    }

    var isConnected: Bool { engine != nil }

    var load: WorldLoad {
        if isReady || phase == .gone { return .ready }
        guard engine != nil, let wanted = streamer?.wantedCount, wanted > 0 else { return .starting }
        return .building(min(0.99, Double(tiles) / Double(wanted)))
    }

    private var tiles: Int { engine.map { Int(ride_engine_tile_count($0)) } ?? 0 }

    func start() {
        guard engine == nil else { return }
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
            log.info("No world assets: riders and trees stay the app's own")
        }
        let streamer = WorldLinkStreamer { [weak self] data in self?.send(data) }
        streamer.dresses(dressed)
        self.streamer = streamer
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

    /// The scene's riders go again (a new look), without rebuilding the world round them.
    func redress() {
        streamer?.redress()
    }

    func stop() {
        if let engine { ride_engine_destroy(engine) }
        engine = nil
        streamer = nil
        surface.resized = nil
        phase = .gone
    }

    func feed(_ scene: WorldScene, x: Double, y: Double) {
        guard let engine else { return }
        streamer?.update(scene, x: x, y: y)
        let now = CACurrentMediaTime()
        let interval = lastFrame.map { Float((now - $0) * 1000) } ?? 0
        lastFrame = now
        if ride_engine_render(engine, interval) == 0 {
            failures = 0
        } else {
            failures += 1
            // A skipped frame (the layer resizing, the window hidden) is normal; a run of them is not.
            if failures == 600, let message = ride_engine_last_error(engine) {
                log.error("The ride engine isn't drawing: \(String(cString: message), privacy: .public)")
            }
        }
        if !isReady, let wanted = streamer?.wantedCount, (wanted > 0 && tiles >= wanted) || started.duration(to: .now) > Self.readyAfter {
            isReady = true
            WorldWarmUp.shared.rideWasReady()
        }
    }

    /// A gallery still, drawn offscreen through the engine and written as Zephyr World writes them.
    func snap(_ id: UInt32, camera: WorldLink.StillCamera, to file: URL) {
        guard let engine else { return onSnapped(id, false) }
        let m = camera.transform
        let columns = [m.columns.0, m.columns.1, m.columns.2, m.columns.3]
        let floats = columns.flatMap { [$0.x, $0.y, $0.z, $0.w] }
        let written = floats.withUnsafeBufferPointer { transform in
            ride_engine_still(engine, transform.baseAddress, camera.fieldOfView, UInt32(RideGallery.size.width),
                              UInt32(RideGallery.size.height), UInt8(RideGallery.quality), file.path) == 0
        }
        if !written, let message = ride_engine_last_error(engine) {
            log.error("A gallery still wasn't written to \(file.path, privacy: .public): \(String(cString: message), privacy: .public)")
        }
        onSnapped(id, written)
    }

    /// The surface reports its own size in pixels; the points and scale are for Zephyr World's link.
    func resize(width: Double, height: Double, scale: Double) {}

    private func send(_ data: Data) {
        guard let engine else { return }
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            ride_engine_feed(engine, base, raw.count)
        }
    }
}
#endif
