// Ride/ZephyrWorld/ZephyrWorld.swift
// Zephyr
//
// Zephyr World on the Mac: a localhost server the Godot renderer connects to, and the renderer's process, started
// with the ride and stopped with it. Bundled as Contents/Helpers/Zephyr World.app, or run from its Godot project.

#if os(macOS)
import Foundation
import Network
import os

@MainActor
final class ZephyrWorld {
    private var listener: NWListener?
    private var connection: NWConnection?
    private var process: Process?
    private(set) var streamer: WorldLinkStreamer?
    private let log = Logger(subsystem: "dev.houwert.zephyr", category: "ZephyrWorld")

    static let godot = URL(fileURLWithPath: "/Applications/Godot.app/Contents/MacOS/Godot")

    /// The helper bundled in the app, else Godot running the project `-ZephyrWorldProject` names.
    static var command: (executable: URL, arguments: [String])? {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Zephyr World.app/Contents/MacOS/Zephyr World")
        if FileManager.default.isExecutableFile(atPath: bundled.path) { return (bundled, []) }
        guard let project = LaunchOptions.worldProject, FileManager.default.isExecutableFile(atPath: godot.path) else { return nil }
        return (godot, ["--path", project.path])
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
            return
        }
        self.listener = listener
        streamer = WorldLinkStreamer { [weak self] data in self?.connection?.send(content: data, completion: .idempotent) }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.accept(connection) }
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard case .ready = state, let port = listener.port?.rawValue else { return }
            Task { @MainActor in self?.launch(command, port: port) }
        }
        listener.start(queue: .main)
    }

    func stop() {
        process?.terminate()
        process = nil
        connection?.cancel()
        connection = nil
        listener?.cancel()
        listener = nil
        streamer = nil
    }

    var isConnected: Bool { connection?.state == .ready }

    /// Streams the scene round the rider, once the renderer is listening.
    func feed(_ scene: WorldScene, x: Double, y: Double) {
        guard isConnected else { return }
        streamer?.update(scene, x: x, y: y)
    }

    private func accept(_ new: NWConnection) {
        connection?.cancel()
        connection = new
        streamer?.reset()
        new.start(queue: .main)
    }

    private func launch(_ command: (executable: URL, arguments: [String]), port: UInt16) {
        let process = Process()
        process.executableURL = command.executable
        process.arguments = command.arguments + ["--", "--port=\(port)"]
        do {
            try process.run()
            self.process = process
            log.info("Zephyr World started on port \(port)")
        } catch {
            log.error("Zephyr World didn't start: \(error.localizedDescription)")
        }
    }
}
#endif
