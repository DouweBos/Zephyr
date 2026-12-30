// Ride/Engine/EngineImports.swift
// Zephyr
//
// The ride engine's imports (ride_imports_*): GPX files and drawn routes built into islands and the route builder's
// routing, run on the engine's threads. The engine decides what to download and keeps the tile cache; this only
// carries its requests over the network, as CoreBluetooth carries the trainer's bytes, and hands back what finished.

import Foundation
import OSLog
import RideEngineC
import ZephyrKit

/// Why an engine job ended without a result: what kind of failure, and the rider's message.
nonisolated struct EngineImportError: LocalizedError, Sendable {
    let kind: String
    let message: String

    var errorDescription: String? { message }
    var isCancelled: Bool { kind == "cancelled" }
    static let cancelled = EngineImportError(kind: "cancelled", message: "")
}

/// How far an island's build has got, and the step it's on.
nonisolated struct ImportProgress: Equatable, Sendable {
    let title: String
    let fraction: Double
}

nonisolated final class EngineImports: @unchecked Sendable {
    let handle: OpaquePointer
    private let state: PumpState

    /// Map and terrain data's credits, which OpenMapTiles', OpenStreetMap's and the terrain tiles' licences require.
    static let attribution: [String] = {
        guard let text = ride_imports_attribution(),
              let lines = try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8)) as? [String] else { return [] }
        return lines
    }()

    /// Imports downloading through `transport`, keeping tiles under `tileCache` (nil keeps none).
    init(tileCache: URL?, transport: any HTTPTransport) {
        if let tileCache { try? FileManager.default.createDirectory(at: tileCache, withIntermediateDirectories: true) }
        handle = tileCache.map { ride_imports_create($0.path) } ?? ride_imports_create(nil)
        state = PumpState(handle: handle, transport: transport)
        let thread = Thread { [state] in state.pump() }
        thread.name = "Zephyr imports"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    deinit {
        // The pump frees the handle once it's out of its wait.
        state.stop()
    }

    /// Moors imported islands' files off Aeolia in this order for every world the engine builds from now on.
    static func moor(_ islands: [Data]) {
        withFiles(islands) { _ = ride_engine_moor_islands($0, $1, $2) }
    }

    /// These islands' routes as the engine builds them, from a world with them moored.
    static func routes(for islands: [Data]) -> [Route] {
        guard EngineRoutes.loadDesign(), let text = withFiles(islands, { ride_engine_imported_routes($0, $1, $2) }),
              let list = try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8)) as? [Any] else { return [] }
        return list.compactMap { ($0 as? [String: Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap(Route.init(engineJSON:)) }
    }

    /// The files as the C calls take them: a pointer and a length each.
    private static func withFiles<T>(_ files: [Data], _ body: ([UnsafePointer<UInt8>?], UnsafeMutablePointer<Int>, Int) -> T) -> T {
        let joined = [UInt8](files.reduce(into: Data()) { $0.append($1) })
        var lengths = files.map(\.count)
        let offsets = lengths.reduce(into: [0]) { $0.append($0.last! + $1) }
        return joined.withUnsafeBufferPointer { buffer in
            let pointers: [UnsafePointer<UInt8>?] = files.indices.map { k in buffer.baseAddress.map { $0 + offsets[k] } }
            return body(pointers, &lengths, files.count)
        }
    }

    /// Starts a job with `start` and waits for its result's JSON, passing its progress on; cancelling stops the job.
    func run(progress: (@Sendable (ImportProgress) -> Void)? = nil, _ start: (OpaquePointer) -> UInt64) async throws -> Data {
        let job = JobID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                state.begin(start: { start(handle) }, job: job, progress: progress, continuation: continuation)
            }
        } onCancel: { [state] in
            state.cancel(job)
        }
    }

    /// A job whose result is a JSON object.
    func object(progress: (@Sendable (ImportProgress) -> Void)? = nil, _ start: (OpaquePointer) -> UInt64) async throws -> [String: Any] {
        let data = try await run(progress: progress, start)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}

/// A job's id once it's started, for cancelling it.
nonisolated final class JobID: @unchecked Sendable {
    private let lock = NSLock()
    private var value: UInt64?
    private var cancelled = false

    /// Records the id; true when the job was cancelled before it started.
    func set(_ id: UInt64) -> Bool { lock.withLock { value = id; return cancelled } }
    func cancel() -> UInt64? { lock.withLock { cancelled = true; return value } }
}

/// The pump's side: waiting jobs, outcomes that came before anyone waited, and the thread's stop.
nonisolated private final class PumpState: @unchecked Sendable {
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "EngineImports")
    private let handle: OpaquePointer
    private let transport: any HTTPTransport
    private let lock = NSLock()
    private var waiting: [UInt64: (continuation: CheckedContinuation<Data, Error>, progress: (@Sendable (ImportProgress) -> Void)?)] = [:]
    private var early: [UInt64: Result<Data, Error>] = [:]
    private var stopped = false
    /// Set, under the lock, once the pump has freed the handle: nothing calls into it after.
    private var freed = false

    init(handle: OpaquePointer, transport: any HTTPTransport) {
        self.handle = handle
        self.transport = transport
    }

    func begin(start: () -> UInt64, job: JobID, progress: (@Sendable (ImportProgress) -> Void)?,
               continuation: CheckedContinuation<Data, Error>) {
        lock.lock()
        guard !freed, !stopped else {
            lock.unlock()
            continuation.resume(throwing: EngineImportError.cancelled)
            return
        }
        let id = start()
        let cancelledEarly = job.set(id)
        if let outcome = early.removeValue(forKey: id) {
            lock.unlock()
            continuation.resume(with: outcome)
            return
        }
        waiting[id] = (continuation, progress)
        if cancelledEarly { ride_imports_cancel(handle, id) }
        lock.unlock()
    }

    func cancel(_ job: JobID) {
        guard let id = job.cancel() else { return }
        lock.withLock { if !freed { ride_imports_cancel(handle, id) } }
    }

    private func respond(_ id: UInt64, status: Int32, body: Data?) {
        lock.withLock {
            guard !freed else { return }
            guard let body else { return ride_imports_respond(handle, id, 0, nil, 0) }
            body.withUnsafeBytes { bytes in
                ride_imports_respond(handle, id, status, bytes.bindMemory(to: UInt8.self).baseAddress, body.count)
            }
        }
    }

    func stop() {
        let left = lock.withLock {
            stopped = true
            defer { waiting = [:] }
            return waiting.values.map(\.continuation)
        }
        for c in left { c.resume(throwing: EngineImportError.cancelled) }
    }

    func pump() {
        while !lock.withLock({ stopped }) {
            guard let text = ride_imports_next(handle, 250) else { continue }
            let data = Data(String(cString: text).utf8)
            guard let event = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            if let fetch = event["fetch"] as? [String: Any] {
                carry(fetch)
            } else if let p = event["progress"] as? [String: Any], let job = (p["job"] as? NSNumber)?.uint64Value {
                let progress = lock.withLock { waiting[job]?.progress }
                progress?(ImportProgress(title: p["title"] as? String ?? "", fraction: p["fraction"] as? Double ?? 0))
            } else if let done = event["done"] as? [String: Any], let job = (done["job"] as? NSNumber)?.uint64Value {
                let result = (try? JSONSerialization.data(withJSONObject: done["result"] ?? [:], options: .fragmentsAllowed)) ?? Data()
                finish(job, .success(result))
            } else if let failed = event["failed"] as? [String: Any], let job = (failed["job"] as? NSNumber)?.uint64Value {
                finish(job, .failure(EngineImportError(kind: failed["kind"] as? String ?? "", message: failed["message"] as? String ?? "")))
            }
        }
        lock.withLock {
            freed = true
            ride_imports_destroy(handle)
        }
    }

    private func finish(_ job: UInt64, _ outcome: Result<Data, Error>) {
        lock.lock()
        guard let waiter = waiting.removeValue(forKey: job) else {
            early[job] = outcome
            lock.unlock()
            return
        }
        lock.unlock()
        waiter.continuation.resume(with: outcome)
    }

    /// One GET the engine asked for, answered with its status and body, or status 0 when it couldn't be made.
    private func carry(_ fetch: [String: Any]) {
        guard let id = (fetch["id"] as? NSNumber)?.uint64Value else { return }
        guard let url = (fetch["url"] as? String).flatMap(URL.init(string:)) else {
            respond(id, status: 0, body: nil)
            return
        }
        var request = URLRequest(url: url)
        request.setValue(fetch["userAgent"] as? String, forHTTPHeaderField: "User-Agent")
        Task.detached(priority: .userInitiated) { [transport] in
            do {
                let (data, response) = try await transport.send(request)
                self.respond(id, status: Int32(response.statusCode), body: data)
            } catch {
                Self.log.info("Couldn't fetch \(url.absoluteString, privacy: .public): \(error.localizedDescription, privacy: .public)")
                self.respond(id, status: 0, body: nil)
            }
        }
    }
}
