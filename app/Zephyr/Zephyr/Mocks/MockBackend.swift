// Mocks/MockBackend.swift
// Zephyr
//
// The backend the mock asks: the Worker's own routes, engine and SQL bundled for JavaScriptCore
// (backend/mock/zephyr-mock-backend.js), read from the repository like the mock catalog. No network.

import Foundation
import JavaScriptCore
import OSLog
import Synchronization
import ZephyrKit

nonisolated final class MockBackend: @unchecked Sendable {
    /// `-ZephyrMockBackend <path>` if given, else the repository's copy, in any configuration.
    @MainActor static let shared: MockBackend = {
        let url = LaunchOptions.mockBackend ?? repositoryCopy
        guard let script = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("The mock needs backend/mock/zephyr-mock-backend.js, not at \(url.path): pass -ZephyrMockBackend")
        }
        return MockBackend(script: script, forecast: Fixtures.forecast())
    }()

    static let repositoryCopy = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../backend/mock/zephyr-mock-backend.js").standardizedFileURL

    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "MockBackend")
    /// The context lives on a thread of its own, created there so JavaScriptCore's heap timers run on its run loop,
    /// never the main one: requests answer off the main thread, as the network's do.
    private let thread = RunLoopThread(name: "dev.houwert.zephyr.mock-backend")
    private var context: JSContext?
    private let queued = Mutex(0)

    /// Calls waiting or running: tests' waits don't count time the backend spends on other tests' calls.
    var isAnswering: Bool { queued.withLock { $0 > 0 } }

    private init(script: String, forecast: [HourlyForecast]) {
        try? thread.sync {
            let context = JSContext()!
            let log: @convention(block) (String, String) -> Void = { level, text in
                level == "error" ? Self.log.error("\(text, privacy: .public)") : Self.log.debug("\(text, privacy: .public)")
            }
            context.setObject(log, forKeyedSubscript: "zephyrLog" as NSString)
            context.exceptionHandler = { _, exception in Self.log.error("mock backend: \(exception?.toString() ?? "", privacy: .public)") }
            context.evaluateScript(script)
            self.context = context
        }
        let hours = (try? JSONSerialization.jsonObject(with: JSONEncoder.zephyr.encode(forecast))) ?? []
        _ = try? call(["op": "start", "forecast": hours])
    }

    /// One call into the bundle, waited for: setup and the mock's first cache fill.
    @discardableResult
    func call(_ message: [String: Any]) throws -> [String: Any] {
        let json = try Self.json(message)
        queued.withLock { $0 += 1 }
        return try thread.sync { try self.counted { try self.invoke(json) } }
    }

    /// One call into the bundle, answered on its thread while the caller's goes on.
    func callAsync(_ message: [String: Any]) async throws -> [String: Any] {
        let json = try Self.json(message)
        return try await withCheckedThrowingContinuation { continuation in
            queued.withLock { $0 += 1 }
            thread.async { continuation.resume(with: Result { try self.counted { try self.invoke(json) } }) }
        }
    }

    /// Only on `thread`. The bundle's promises settle before JavaScriptCore returns, so the answer is here at once.
    private func invoke(_ json: String) throws -> [String: Any] {
        var answer: String?
        let done: @convention(block) (String) -> Void = { answer = $0 }
        context?.objectForKeyedSubscript("ZephyrMockBackend")?
            .invokeMethod("call", withArguments: [json, unsafeBitCast(done, to: AnyObject.self)])
        guard let answer, let object = try JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any] else {
            throw MockBackendError.noAnswer
        }
        if let error = object["error"] as? String { throw MockBackendError.failed(error) }
        return object
    }

    /// Runs a call counted in `queued` when it was scheduled.
    private func counted<T>(_ work: () throws -> T) rethrows -> T {
        defer { queued.withLock { $0 -= 1 } }
        return try work()
    }

    private static func json(_ message: [String: Any]) throws -> String {
        String(bytes: try JSONSerialization.data(withJSONObject: message), encoding: .utf8) ?? "{}"
    }

    /// A backend of its own for one mock rider, seeded once per `template` and copied after that.
    func backend(template: String, seed: () throws -> [String: Any]) throws -> Int {
        let created = try call(["op": "create", "template": template])
        guard let id = created["id"] as? Int else { throw MockBackendError.noAnswer }
        if created["seeded"] as? Bool != true {
            try call(["op": "seed", "id": id, "rider": try seed(), "now": Self.millis(.now)])
            try call(["op": "save", "id": id, "template": template])
        }
        return id
    }

    // swiftlint:disable:next function_parameter_count
    func request(backend id: Int, method: String, path: String, body: Data?, userID: String, now: Date) throws -> (Int, Data) {
        Self.response(try call(Self.request(backend: id, method: method, path: path, body: body, userID: userID, now: now)))
    }

    // swiftlint:disable:next function_parameter_count
    func requestAsync(backend id: Int, method: String, path: String, body: Data?, userID: String, now: Date) async throws -> (Int, Data) {
        Self.response(try await callAsync(Self.request(backend: id, method: method, path: path, body: body, userID: userID, now: now)))
    }

    // swiftlint:disable:next function_parameter_count
    private static func request(backend id: Int, method: String, path: String, body: Data?, userID: String, now: Date) -> [String: Any] {
        var request: [String: Any] = ["method": method, "path": path, "userId": userID, "now": millis(now)]
        if let body {
            // A FIT isn't text: it crosses to JavaScript as base64.
            if let text = String(data: body, encoding: .utf8) { request["body"] = text } else { request["bodyBase64"] = body.base64EncodedString() }
        }
        return ["op": "request", "id": id, "request": request]
    }

    private static func response(_ answer: [String: Any]) -> (Int, Data) {
        (answer["status"] as? Int ?? 500, Data((answer["body"] as? String ?? "").utf8))
    }

    /// Tests only: weeks put straight into a rider's plan as a new revision, for plans no op makes.
    func putWeeks(backend id: Int, userID: String, weeks: [TrainingWeek], now: Date) throws {
        let json = try JSONSerialization.jsonObject(with: JSONEncoder.zephyr.encode(weeks))
        try call(["op": "putWeeks", "id": id, "userId": userID, "weeks": json, "now": Self.millis(now)])
    }

    /// What the backend sent each mock provider: workouts, calendar entries and ride uploads, in order.
    func providerLog(backend id: Int) throws -> [MockProviderEvent] {
        let answer = try call(["op": "providerLog", "id": id])
        let data = try JSONSerialization.data(withJSONObject: answer["log"] ?? [])
        return try JSONDecoder().decode([MockProviderEvent].self, from: data)
    }

    /// Frees a rider's backend once nothing asks it any more, so a long test run doesn't pile up databases.
    func drop(backend id: Int) {
        thread.async { _ = try? self.invoke("{\"op\":\"drop\",\"id\":\(id)}") }
    }

    static func millis(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }
}

nonisolated struct MockProviderEvent: Decodable, Hashable {
    var provider: String
    var kind: String
    var ids: [String]
    var names: [String]
}

nonisolated enum MockBackendError: Error {
    case noAnswer
    case failed(String)
}

/// A mock rider's transport: every API call answered by their backend in JavaScriptCore.
nonisolated struct MockBackendTransport: HTTPTransport {
    let lease: MockBackendLease
    let userID: String
    var backend: MockBackend { lease.backend }
    var id: Int { lease.id }

    init(backend: MockBackend, id: Int, userID: String) {
        lease = MockBackendLease(backend: backend, id: id)
        self.userID = userID
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if await LaunchOptions.mockOffline { throw URLError(.notConnectedToInternet) }
        // The world's tiles are the checkout's level, served without the JavaScript backend.
        if let tiles = MockWorldTiles.shared.answer(request) { return tiles }
        guard let url = request.url else { throw APIError.badResponse }
        let (status, data) = try await backend.requestAsync(backend: id, method: request.httpMethod ?? "GET", path: Self.path(url),
                                                            body: request.httpBody, userID: userID, now: .now)
        return (data, try Self.response(url, status))
    }

    /// The same call, answered before it returns: the mock fills its first cache this way, so screens open with data.
    func sendNow(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw APIError.badResponse }
        let (status, data) = try backend.request(backend: id, method: request.httpMethod ?? "GET", path: Self.path(url),
                                                 body: request.httpBody, userID: userID, now: .now)
        return (data, try Self.response(url, status))
    }

    private static func path(_ url: URL) -> String { url.path + (url.query.map { "?\($0)" } ?? "") }

    private static func response(_ url: URL, _ status: Int) throws -> HTTPURLResponse {
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            throw APIError.badResponse
        }
        return response
    }

    /// GETs `path` and decodes it, at once.
    func get<T: Decodable>(_ path: String, as type: T.Type = T.self) throws -> T {
        guard let url = URL(string: path, relativeTo: AppSession.mockBaseURL) else { throw APIError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let (data, response) = try sendNow(request)
        guard (200..<300).contains(response.statusCode) else { throw APIError.server(status: response.statusCode, code: "mock") }
        return try JSONDecoder.zephyr.decode(T.self, from: data)
    }
}

/// Holds a rider's backend for as long as a transport to it lives.
nonisolated final class MockBackendLease: Sendable {
    let backend: MockBackend
    let id: Int

    init(backend: MockBackend, id: Int) {
        self.backend = backend
        self.id = id
    }

    deinit { backend.drop(backend: id) }
}

/// Every request fails as offline: the mock never touches the network.
nonisolated struct OfflineTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
}

/// A thread running its own run loop, for work that must stay on one thread and off the main one.
nonisolated final class RunLoopThread: Thread, @unchecked Sendable {
    private let started = DispatchSemaphore(value: 0)
    private var runLoop: CFRunLoop?

    init(name: String) {
        super.init()
        self.name = name
        qualityOfService = .userInitiated
        // JavaScriptCore runs the bundle's deep calls on this stack: the main thread's 8 MB, not a thread's 512 KB.
        stackSize = 8 << 20
        start()
        started.wait()
    }

    override func main() {
        runLoop = CFRunLoopGetCurrent()
        // A port keeps the run loop running when nothing else is scheduled on it.
        RunLoop.current.add(NSMachPort(), forMode: .default)
        started.signal()
        while true { RunLoop.current.run(mode: .default, before: .distantFuture) }
    }

    func async(_ work: @escaping @Sendable () -> Void) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, work)
        CFRunLoopWakeUp(runLoop)
    }

    /// Runs `work` on the thread and waits for it.
    func sync<T>(_ work: @escaping () throws -> T) throws -> T {
        if Thread.current === self { return try work() }
        let box = SyncBox<T>()
        nonisolated(unsafe) let work = work
        async {
            box.result = Result { try work() }
            box.done.signal()
        }
        box.done.wait()
        return try box.result!.get()
    }
}

nonisolated private final class SyncBox<T>: @unchecked Sendable {
    var result: Result<T, Error>?
    let done = DispatchSemaphore(value: 0)
}
