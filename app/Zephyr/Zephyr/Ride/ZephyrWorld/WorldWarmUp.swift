// Ride/ZephyrWorld/WorldWarmUp.swift
// Zephyr
//
// After an install or update, rides the new Zephyr World helper once, hidden, so macOS compiles its GPU pipelines
// before the first real ride rather than during it.

#if os(macOS)
import Foundation
import os
import Security
import ZephyrKit

@MainActor
final class WorldWarmUp {
    static let shared = WorldWarmUp()
    /// The code hash of the helper last warmed: macOS keeps its compiled pipelines by it, so a new one starts cold.
    static let warmedKey = "ZephyrWorldWarmedHelper"
    /// After launch, so Zephyr's own start comes first.
    static let delay: Duration = .seconds(5)
    /// Drawing on past ready, so the riders, shadows and post stack have all drawn.
    static let settle: Duration = .seconds(8)
    static let timeout: Duration = .seconds(180)
    static let route = "polder-loop"

    private var task: Task<Void, Never>?
    private var world: ZephyrWorld?
    private let log = Logger(subsystem: "dev.houwert.zephyr", category: "ZephyrWorld")

    /// Warms the bundled helper once it has a code hash not warmed before; never for a project run from Godot.
    func startIfNeeded() {
        guard task == nil, !LaunchOptions.isSandboxed, LaunchOptions.worldProject == nil,
              let helper = Self.helperHash, UserDefaults.standard.string(forKey: Self.warmedKey) != helper else { return }
        task = Task { [weak self] in
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled else { return }
            await self?.run(helper)
        }
    }

    /// A ride wants the renderer: it goes first, and the warm-up stops.
    func cancel() {
        task?.cancel()
        task = nil
        world?.stop()
        world = nil
    }

    /// A ride's world came in, which warmed the helper as well as a warm-up would.
    func rideWasReady() {
        if let helper = Self.helperHash { UserDefaults.standard.set(helper, forKey: Self.warmedKey) }
    }

    private func run(_ helper: String) async {
        guard let route = RouteLibrary.route(id: Self.route) else { return }
        let world = ZephyrWorld(background: true)
        self.world = world
        world.resize(width: 1280, height: 800, scale: 2)
        world.start()
        let scene = WorldScene()
        let clock = ContinuousClock(), began = clock.now
        var readyAt: ContinuousClock.Instant?
        var distance = 0.0
        while !Task.isCancelled, world.phase != .gone, began.duration(to: clock.now) < Self.timeout {
            scene.update(route: route, distance: distance, cadence: 85, speed: 8, dt: 1 / 30)
            let here = route.position(at: distance)
            world.feed(scene, x: here.x, y: here.y)
            if readyAt == nil, world.load == .ready { readyAt = clock.now }
            if let readyAt, readyAt.duration(to: clock.now) > Self.settle { break }
            distance += 8.0 / 30
            try? await Task.sleep(for: .milliseconds(33))
        }
        if readyAt != nil, world.phase != .gone, !Task.isCancelled {
            UserDefaults.standard.set(helper, forKey: Self.warmedKey)
            let seconds = began.duration(to: clock.now).components.seconds
            log.info("Zephyr World warmed in \(seconds, privacy: .public) s")
        }
        world.stop()
        if self.world === world { self.world = nil }
    }

    /// The bundled helper's code directory hash, which changes with every install or update.
    static var helperHash: String? {
        guard let executable = ZephyrWorld.command?.executable else { return nil }
        let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, [], &info) == errSecSuccess,
              let hash = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data else { return nil }
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}
#endif
