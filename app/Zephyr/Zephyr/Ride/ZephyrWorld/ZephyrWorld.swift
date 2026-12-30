// Ride/ZephyrWorld/ZephyrWorld.swift
// Zephyr
//
// Zephyr World on the Mac: a localhost server the Godot renderer connects to, and the renderer's process, started
// with the ride and stopped with it. Bundled as Contents/Helpers/Zephyr World.app, or run from its Godot project.

#if os(macOS)
import Foundation
import Network
import os
import simd

@MainActor
final class ZephyrWorld {
    enum Phase: Equatable {
        /// Started, not yet showing the world.
        case starting
        /// Drawing into the layer with this id, for Zephyr's window to show.
        case surface(UInt32)
        /// Drawing in a window of its own: run from a project without the native extension built.
        case ownWindow
        /// Drawn by the Rust ride engine in Zephyr's own window (RustWorld).
        case engine
        /// Never connected, or quit: the flat ride view takes over.
        case gone
    }

    private(set) var phase = Phase.starting
    /// A warm-up run nobody watches: the renderer runs at utility priority.
    private let isBackground: Bool
    /// Tiles the renderer has built, and whether it has said the road round the rider is in.
    private var tilesBuilt = 0
    private var isReady = false
    /// When the renderer last showed it was getting on: connecting, sharing its layer, building a tile.
    private var lastProgress = ContinuousClock.now
    private var listener: NWListener?
    private var connection: NWConnection?
    private var process: Process?
    private var received = Data()
    private var viewSize: (size: CGSize, scale: Double)?
    private(set) var streamer: WorldLinkStreamer?
    /// A gallery still is written (its id), or couldn't be.
    var onSnapped: (UInt32, Bool) -> Void = { _, _ in }
    private let log = Logger(subsystem: "dev.houwert.zephyr", category: "ZephyrWorld")

    init(background: Bool = false) {
        isBackground = background
    }

    static let godot = URL(fileURLWithPath: "/Applications/Godot.app/Contents/MacOS/Godot")
    /// The renderer connects once its models are loaded, about a second; a cold first launch gets a minute before the
    /// ride falls back to the flat ride view.
    static let connectTimeout: Duration = .seconds(60)
    /// Not ready this long after starting, the renderer is watched: stalled, the flat ride view takes over rather than
    /// the ride starting under the renderer's dark cover; still building, it waits up to `giveUpAfter`.
    static let readyTimeout: Duration = .seconds(90)
    static let stallTimeout: Duration = .seconds(15)
    static let giveUpAfter: Duration = .seconds(240)

    /// Whether a renderer not yet ready should give way to the flat ride view.
    nonisolated static func hasStalled(sinceProgress: Duration, sinceStart: Duration) -> Bool {
        sinceStart >= readyTimeout && (sinceProgress >= stallTimeout || sinceStart >= giveUpAfter)
    }

    /// How far the world has got, for the ride's loading card: starting until the renderer connects, then the tiles
    /// built of those wanted round the rider, ready once it says so (or the flat ride view takes over).
    var load: WorldLoad {
        if isReady || phase == .gone { return .ready }
        guard isConnected, let wanted = streamer?.wantedCount, wanted > 0 else { return .starting }
        return .building(min(0.99, Double(tilesBuilt) / Double(wanted)))
    }

    /// Godot running the project `-ZephyrWorldProject` names, else the helper bundled in the app.
    static var command: (executable: URL, arguments: [String])? {
        if let project = LaunchOptions.worldProject, FileManager.default.isExecutableFile(atPath: godot.path) {
            return (godot, ["--path", project.path])
        }
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Zephyr World.app/Contents/MacOS/Zephyr World")
        return FileManager.default.isExecutableFile(atPath: bundled.path) ? (bundled, []) : nil
    }

    static var isAvailable: Bool { command != nil }

    /// Listens on a free localhost port, then starts the renderer pointed at it.
    func start() {
        guard listener == nil, let command = Self.command else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            log.error("Zephyr World's link didn't open: \(error.localizedDescription)")
            phase = .gone
            return
        }
        self.listener = listener
        streamer = WorldLinkStreamer { [weak self] data in self?.connection?.send(content: data, completion: .idempotent) }
        listener.newConnectionHandler = { [weak self] connection in
            let world = self
            Task { @MainActor in world?.accept(connection) }
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard case .ready = state, let port = listener.port?.rawValue else { return }
            let world = self
            Task { @MainActor in world?.launch(command, port: port) }
        }
        listener.start(queue: .main)
        Task { [weak self] in
            try? await Task.sleep(for: Self.connectTimeout)
            guard let self, connection == nil, listener === self.listener else { return }
            log.error("Zephyr World didn't connect")
            stop()
        }
        let began = ContinuousClock.now
        lastProgress = began
        Task { [weak self] in
            try? await Task.sleep(for: Self.readyTimeout)
            while true {
                guard let world = self, !world.isReady, listener === world.listener else { return }
                let now = ContinuousClock.now
                if Self.hasStalled(sinceProgress: now - world.lastProgress, sinceStart: now - began) {
                    world.log.error("Zephyr World stalled before it was ready")
                    world.stop()
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stop() {
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        connection?.cancel()
        connection = nil
        listener?.cancel()
        listener = nil
        streamer = nil
        phase = .gone
    }

    var isConnected: Bool { connection?.state == .ready }

    /// Streams the scene round the rider, once the renderer is listening.
    func feed(_ scene: WorldScene, x: Double, y: Double) {
        guard isConnected else { return }
        streamer?.update(scene, x: x, y: y)
    }

    /// Asks the renderer for a gallery still; without one connected it can't be taken.
    func snap(_ id: UInt32, camera: WorldLink.StillCamera, to file: URL) {
        guard isConnected, let connection else { return onSnapped(id, false) }
        connection.send(content: WorldLink.snap(id: id, camera: camera, size: RideGallery.size, quality: RideGallery.quality, path: file.path),
                        completion: .idempotent)
    }

    /// The view the world fills has a new size; the renderer draws at it.
    func resize(width: Double, height: Double, scale: Double) {
        guard width > 0, height > 0 else { return }
        viewSize = (CGSize(width: width, height: height), scale)
        connection?.send(content: WorldLink.view(width: width, height: height, scale: scale), completion: .idempotent)
    }

    private func accept(_ new: NWConnection) {
        connection?.cancel()
        connection = new
        log.info("Zephyr World connected")
        received = Data()
        tilesBuilt = 0
        isReady = false
        lastProgress = .now
        streamer?.reset()
        new.start(queue: .main)
        if let viewSize { resize(width: viewSize.size.width, height: viewSize.size.height, scale: viewSize.scale) }
        receive(on: new)
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            let world = self
            Task { @MainActor in
                guard let self = world, connection === self.connection else { return }
                if let data { self.received.append(data) }
                for (type, payload) in WorldLink.replies(&self.received) { self.handle(type, payload) }
                if isComplete || error != nil {
                    self.log.info("Zephyr World disconnected")
                    self.stop()
                } else {
                    self.receive(on: connection)
                }
            }
        }
    }

    private func handle(_ type: WorldLink.Reply, _ payload: Data) {
        let word = payload.count >= 4 ? payload.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian : nil
        switch type {
        case .surface:
            if let id = word { phase = id == 0 ? .ownWindow : .surface(id) }
            lastProgress = .now
        case .dressing:
            streamer?.dresses(payload.first == 1)
        case .progress:
            if let count = word, count != tilesBuilt {
                tilesBuilt = Int(count)
                lastProgress = .now
            }
        case .snapped:
            if let id = word { onSnapped(id, payload.count > 4 && payload[payload.startIndex + 4] == 1) }
        case .ready:
            isReady = true
            log.info("Zephyr World ready")
            if !isBackground { WorldWarmUp.shared.rideWasReady() }
        }
    }

    private func launch(_ command: (executable: URL, arguments: [String]), port: UInt16) {
        let process = Process()
        process.executableURL = command.executable
        process.arguments = command.arguments + ["--", "--port=\(port)"]
        var environment = ProcessInfo.processInfo.environment
        environment["ZEPHYR_WORLD_EMBED"] = "1"
        process.environment = environment
        if isBackground { process.qualityOfService = .utility }
        process.terminationHandler = { [weak self] ended in
            let status = ended.terminationStatus
            let id = ObjectIdentifier(ended)
            let world = self
            Task { @MainActor in
                guard let self = world, self.process.map(ObjectIdentifier.init) == id else { return }
                self.log.error("Zephyr World quit (\(status))")
                self.stop()
            }
        }
        do {
            try process.run()
            self.process = process
            log.info("Zephyr World started on port \(port)")
        } catch {
            log.error("Zephyr World didn't start: \(error.localizedDescription)")
            stop()
        }
    }
}
#endif
