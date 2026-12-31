import Foundation

/// Sends HTTP requests; tests stub it.
public protocol HTTPTransport: Sendable {
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
  public init() {}

  public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
    return (data, http)
  }
}

public enum APIError: LocalizedError, Equatable {
  case badResponse
  case server(status: Int, code: String)
  /// The backend said why it won't: a sentence for the rider.
  case refused(String)
  case signedOut

  public var errorDescription: String? {
    switch self {
    case .badResponse: "The server sent something unexpected."
    case .server(_, "rate_limited"): "Too many requests. Try again in a minute."
    case .server(_, "not_found"): "Not connected."
    case .server(let status, let code): "The server said no (\(status) \(code))."
    case .refused(let reason): reason
    case .signedOut: "Sign in to Zephyr."
    }
  }
}

public struct ServerConfig: Codable, Hashable, Sendable {
  public struct Provider: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var capabilities: [String]
  }
  public var clerkPublishableKey: String
  public var providers: [Provider]
}

public struct ProviderState: Codable, Hashable, Sendable {
  public var id: String
  public var connected: Bool
  public var athleteName: String?
  public var connectedAt: Double?
}

/// A JSON value the API carries opaquely: profile fields, settings ops.
nonisolated public enum JSONValue: Codable, Hashable, Sendable {
  case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

  public init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() { self = .null }
    else if let v = try? c.decode(Bool.self) { self = .bool(v) }
    else if let v = try? c.decode(Double.self) { self = .number(v) }
    else if let v = try? c.decode(String.self) { self = .string(v) }
    else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
    else { self = .object(try c.decode([String: JSONValue].self)) }
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .null: try c.encodeNil()
    case .bool(let v): try c.encode(v)
    case .number(let v): try c.encode(v)
    case .string(let v): try c.encode(v)
    case .array(let v): try c.encode(v)
    case .object(let v): try c.encode(v)
    }
  }

  @MainActor public init<T: Encodable>(encoding value: T) throws {
    self = try JSONDecoder.zephyr.decode(JSONValue.self, from: JSONEncoder.zephyr.encode(value))
  }

  @MainActor public func decode<T: Decodable>(_ type: T.Type) throws -> T {
    try JSONDecoder.zephyr.decode(T.self, from: JSONEncoder.zephyr.encode(self))
  }
}

/// The Zephyr Worker. Authenticated calls carry the Clerk session token.
public final class ZephyrAPI: Sendable {
  public let baseURL: URL
  private let transport: HTTPTransport
  private let token: @Sendable () async throws -> String?

  public init(baseURL: URL, transport: HTTPTransport = URLSessionTransport(), token: @escaping @Sendable () async throws -> String?) {
    self.baseURL = baseURL
    self.transport = transport
    self.token = token
  }

  public func config() async throws -> ServerConfig { try await get("api/config", authenticated: false) }

  /// The public workout catalog; nil when the server's copy still matches `etag`.
  public func catalog(etag: String?) async throws -> (catalog: WorkoutCatalog, data: Data, etag: String?)? {
    var request = try await request("GET", "api/catalog", authenticated: false)
    if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
    let (data, response) = try await transport.send(request)
    if response.statusCode == 304 { return nil }
    guard (200..<300).contains(response.statusCode) else { throw APIError.server(status: response.statusCode, code: "catalog") }
    return (try WorkoutCatalog.decode(data), data, response.value(forHTTPHeaderField: "ETag"))
  }

  public func uploadFIT(_ data: Data, activityID: String) async throws {
    var request = try await request("PUT", "api/fit/\(activityID)")
    request.httpBody = data
    request.setValue("application/vnd.ant.fit", forHTTPHeaderField: "Content-Type")
    _ = try await perform(request)
  }

  /// The rider's imported routes in the account, deleted ones as tombstones.
  public func importedRoutes() async throws -> [RouteSync.Entry] {
    struct Response: Decodable { var routes: [RouteSync.Entry] }
    let response: Response = try await get("api/routes")
    return response.routes
  }

  /// Puts an island file in the account; false where the account's copy is newer.
  @discardableResult
  public func putRoute(id: String, json: Data, updatedAt: Double) async throws -> Bool {
    var request = try await request("PUT", "api/routes/\(id)?updatedAt=\(Int(updatedAt))")
    request.httpBody = json
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    return try JSONDecoder.zephyr.decode(Accepted.self, from: try await perform(request)).accepted
  }

  public func routeFile(id: String) async throws -> Data {
    try await perform(try await request("GET", "api/routes/\(id)"))
  }

  /// Leaves a tombstone for the route in the account; false where the account's copy is newer.
  @discardableResult
  public func deleteRoute(id: String, updatedAt: Double) async throws -> Bool {
    let request = try await request("DELETE", "api/routes/\(id)?updatedAt=\(Int(updatedAt))")
    return try JSONDecoder.zephyr.decode(Accepted.self, from: try await perform(request)).accepted
  }

  private struct Accepted: Decodable { var accepted: Bool }

  /// Who rides on Aeolia right now, as the backend's JSON (`Lobby` in api/), handed to the ride engine as it is.
  public func worldLobby() async throws -> Data {
    try await perform(try await request("GET", "api/world/lobby", authenticated: false))
  }

  /// A thumbs-up to rider `to`; the one they now and then give back, `inSeconds` from now.
  public func sendKudos(to id: Int) async throws -> KudosBack? {
    struct Body: Encodable { var to: Int }
    struct Answer: Decodable { var back: KudosBack? }
    let answer: Answer = try await send("POST", "api/world/kudos", body: Body(to: id))
    return answer.back
  }

  public func providers() async throws -> [ProviderState] { try await get("api/providers") }

  public func authorize(_ provider: ProviderID) async throws -> URL {
    struct Response: Decodable { var url: URL }
    let response: Response = try await send("POST", "api/providers/\(provider.rawValue)/authorize", body: [String: String]())
    return response.url
  }

  public func disconnect(_ provider: ProviderID) async throws {
    let _: [String: Bool] = try await send("DELETE", "api/providers/\(provider.rawValue)", body: Optional<String>.none)
  }

  public func activities(_ provider: ProviderID, after: Date) async throws -> [Activity] {
    struct Response: Decodable { var activities: [Activity] }
    let response: Response = try await get("api/providers/\(provider.rawValue)/activities?after=\(Int(after.timeIntervalSince1970))")
    return response.activities
  }

  /// Uploads the rider's stored Zephyr rides from the last `days` to a provider that takes rides.
  public func backfillRides(_ provider: ProviderID, days: Int) async throws -> RideBackfillResult {
    struct Body: Encodable { var days: Int }
    return try await send("POST", "api/providers/\(provider.rawValue)/backfill", body: Body(days: days))
  }

  // MARK: - Plumbing

  func get<T: Decodable>(_ path: String, authenticated: Bool = true) async throws -> T {
    let request = try await request("GET", path, authenticated: authenticated)
    return try JSONDecoder.zephyr.decode(T.self, from: try await perform(request))
  }

  func send<T: Decodable, B: Encodable>(_ method: String, _ path: String, body: B?) async throws -> T {
    var request = try await request(method, path)
    if let body {
      request.httpBody = try JSONEncoder.zephyr.encode(body)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    return try JSONDecoder.zephyr.decode(T.self, from: try await perform(request))
  }

  private func request(_ method: String, _ path: String, authenticated: Bool = true) async throws -> URLRequest {
    guard let url = URL(string: path, relativeTo: baseURL) else { throw APIError.badResponse }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if authenticated {
      guard let token = try await token() else { throw APIError.signedOut }
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    return request
  }

  private func perform(_ request: URLRequest) async throws -> Data {
    let (data, response) = try await transport.send(request)
    guard (200..<300).contains(response.statusCode) else {
      let body = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
      if [400, 409].contains(response.statusCode), let reason = body["reason"] { throw APIError.refused(reason) }
      throw APIError.server(status: response.statusCode, code: body["error"] ?? "unknown")
    }
    return data
  }

  /// A file as the body (`?fileName=` naming it), answered as JSON.
  func upload<T: Decodable>(_ path: String, data: Data, fileName: String) async throws -> T {
    let name = fileName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?"))) ?? ""
    var request = try await request("POST", "\(path)?fileName=\(name)")
    request.httpBody = data
    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    return try JSONDecoder.zephyr.decode(T.self, from: try await perform(request))
  }
}

/// A thumbs-up a rider gives back through the backend, a few seconds after yours.
nonisolated public struct KudosBack: Decodable, Hashable, Sendable {
  public let id: Int
  public let inSeconds: Int
}
