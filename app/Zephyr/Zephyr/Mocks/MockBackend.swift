// Mocks/MockBackend.swift
// Zephyr
//
// The backend the mock asks: the Worker's own routes, engine and SQL bundled for JavaScriptCore
// (backend/mock/zephyr-mock-backend.js), read from the repository like the mock catalog. No network.

import Foundation
import JavaScriptCore
import OSLog
import ZephyrKit

final class MockBackend: @unchecked Sendable {
    /// `-ZephyrMockBackend <path>` if given, else the repository's copy, in any configuration.
    static let shared: MockBackend = {
        let url = LaunchOptions.mockBackend ?? repositoryCopy
        guard let script = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("The mock needs backend/mock/zephyr-mock-backend.js, not at \(url.path): pass -ZephyrMockBackend")
        }
        return MockBackend(script: script, forecast: Fixtures.forecast())
    }()

    static let repositoryCopy = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../backend/mock/zephyr-mock-backend.js").standardizedFileURL

    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "MockBackend")
    // One context, used from this queue only.
    private let queue = DispatchQueue(label: "dev.houwert.zephyr.mock-backend")
    private let context: JSContext

    private init(script: String, forecast: [HourlyForecast]) {
        context = JSContext()
        let log: @convention(block) (String, String) -> Void = { level, text in
            level == "error" ? Self.log.error("\(text, privacy: .public)") : Self.log.debug("\(text, privacy: .public)")
        }
        context.setObject(log, forKeyedSubscript: "zephyrLog" as NSString)
        context.exceptionHandler = { _, exception in Self.log.error("mock backend: \(exception?.toString() ?? "", privacy: .public)") }
        context.evaluateScript(script)
        let hours = (try? JSONSerialization.jsonObject(with: JSONEncoder.zephyr.encode(forecast))) ?? []
        _ = try? call(["op": "start", "forecast": hours])
    }

    /// One call into the bundle; its promises settle before JavaScriptCore returns, so the answer is here at once.
    @discardableResult
    func call(_ message: [String: Any]) throws -> [String: Any] {
        try queue.sync {
            let json = String(bytes: try JSONSerialization.data(withJSONObject: message), encoding: .utf8) ?? "{}"
            var answer: String?
            let done: @convention(block) (String) -> Void = { answer = $0 }
            context.objectForKeyedSubscript("ZephyrMockBackend")?
                .invokeMethod("call", withArguments: [json, unsafeBitCast(done, to: AnyObject.self)])
            guard let answer, let object = try JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any] else {
                throw MockBackendError.noAnswer
            }
            if let error = object["error"] as? String { throw MockBackendError.failed(error) }
            return object
        }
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
        var request: [String: Any] = ["method": method, "path": path, "userId": userID, "now": Self.millis(now)]
        if let body {
            // A FIT isn't text: it crosses to JavaScript as base64.
            if let text = String(data: body, encoding: .utf8) { request["body"] = text } else { request["bodyBase64"] = body.base64EncodedString() }
        }
        let answer = try call(["op": "request", "id": id, "request": request])
        return (answer["status"] as? Int ?? 500, Data((answer["body"] as? String ?? "").utf8))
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
        queue.async { [context] in
            let json = "{\"op\":\"drop\",\"id\":\(id)}"
            let ignore: @convention(block) (String) -> Void = { _ in }
            context.objectForKeyedSubscript("ZephyrMockBackend")?
                .invokeMethod("call", withArguments: [json, unsafeBitCast(ignore, to: AnyObject.self)])
        }
    }

    static func millis(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }
}

struct MockProviderEvent: Decodable, Hashable {
    var provider: String
    var kind: String
    var ids: [String]
    var names: [String]
}

enum MockBackendError: Error {
    case noAnswer
    case failed(String)
}

/// A mock rider's transport: every API call answered by their backend in JavaScriptCore.
struct MockBackendTransport: HTTPTransport {
    let lease: MockBackendLease
    let userID: String
    var backend: MockBackend { lease.backend }
    var id: Int { lease.id }

    init(backend: MockBackend, id: Int, userID: String) {
        lease = MockBackendLease(backend: backend, id: id)
        self.userID = userID
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if LaunchOptions.mockOffline { throw URLError(.notConnectedToInternet) }
        return try sendNow(request)
    }

    /// The same call, answered before it returns: the mock fills its first cache this way, so screens open with data.
    func sendNow(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw APIError.badResponse }
        let path = url.path + (url.query.map { "?\($0)" } ?? "")
        let (status, data) = try backend.request(backend: id, method: request.httpMethod ?? "GET", path: path, body: request.httpBody,
                                                 userID: userID, now: .now)
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            throw APIError.badResponse
        }
        return (data, response)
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
final class MockBackendLease: Sendable {
    let backend: MockBackend
    let id: Int

    init(backend: MockBackend, id: Int) {
        self.backend = backend
        self.id = id
    }

    deinit { backend.drop(backend: id) }
}

/// Every request fails as offline: the mock never touches the network.
struct OfflineTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
}
