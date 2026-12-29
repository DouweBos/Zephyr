import Foundation

/// Just enough HTTP/1.1 for MCP's Streamable HTTP transport from one local client: Content-Length bodies, keep-alive.
nonisolated public struct MCPHTTPRequest: Hashable, Sendable {
  public var method: String
  public var path: String
  /// Lowercased names.
  public var headers: [String: String]
  public var body: Data

  static let maxBodySize = 8 * 1024 * 1024

  public enum ParseResult: Hashable, Sendable {
    case incomplete
    case invalid
    /// The request and how many bytes of the buffer it used.
    case complete(MCPHTTPRequest, consumed: Int)
  }

  public static func parse(_ buffer: Data) -> ParseResult {
    guard let headerEnd = buffer.firstRange(of: Data("\r\n\r\n".utf8)) else {
      return buffer.count > 64 * 1024 ? .invalid : .incomplete
    }
    let head = String(decoding: buffer[buffer.startIndex..<headerEnd.lowerBound], as: UTF8.self)
    var lines = head.components(separatedBy: "\r\n")
    let requestLine = lines.removeFirst().split(separator: " ")
    guard requestLine.count >= 2 else { return .invalid }
    var headers: [String: String] = [:]
    for line in lines {
      guard let colon = line.firstIndex(of: ":") else { continue }
      headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] =
        line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
    let length = Int(headers["content-length"] ?? "0") ?? -1
    guard length >= 0, length <= maxBodySize else { return .invalid }
    let bodyStart = headerEnd.upperBound
    guard buffer.distance(from: bodyStart, to: buffer.endIndex) >= length else { return .incomplete }
    let bodyEnd = buffer.index(bodyStart, offsetBy: length)
    let request = MCPHTTPRequest(
      method: String(requestLine[0]).uppercased(), path: String(requestLine[1]), headers: headers, body: Data(buffer[bodyStart..<bodyEnd]))
    return .complete(request, consumed: buffer.distance(from: buffer.startIndex, to: bodyEnd))
  }

  /// Constant time, so the token can't be guessed byte by byte.
  public func isAuthorized(token: String) -> Bool {
    let expected = Array("Bearer \(token)".utf8)
    let given = Array((headers["authorization"] ?? "").utf8)
    guard expected.count == given.count else { return false }
    return zip(expected, given).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
  }
}

nonisolated public struct MCPHTTPResponse: Sendable {
  public var status: Int
  public var headers: [(String, String)] = []
  public var body = Data()

  public init(status: Int, headers: [(String, String)] = [], body: Data = Data()) {
    self.status = status
    self.headers = headers
    self.body = body
  }

  public static func json(_ body: Data) -> MCPHTTPResponse {
    MCPHTTPResponse(status: 200, headers: [("Content-Type", "application/json")], body: body)
  }

  var reason: String {
    switch status {
    case 200: "OK"
    case 202: "Accepted"
    case 400: "Bad Request"
    case 401: "Unauthorized"
    case 404: "Not Found"
    case 405: "Method Not Allowed"
    default: "Error"
    }
  }

  public var serialized: Data {
    var head = "HTTP/1.1 \(status) \(reason)\r\n"
    for (name, value) in headers { head += "\(name): \(value)\r\n" }
    head += "Content-Length: \(body.count)\r\nConnection: keep-alive\r\n\r\n"
    return Data(head.utf8) + body
  }
}

extension MCPDispatcher {
  public static let path = "/mcp"

  /// One HTTP request answered: the bearer token first, then POST to /mcp only.
  public func respond(to request: MCPHTTPRequest, token: String) async -> MCPHTTPResponse {
    guard request.isAuthorized(token: token) else { return MCPHTTPResponse(status: 401, headers: [("WWW-Authenticate", "Bearer")]) }
    guard request.path.split(separator: "?").first.map(String.init) == Self.path else { return MCPHTTPResponse(status: 404) }
    // No server-initiated stream (GET) or session to end (DELETE).
    guard request.method == "POST" else { return MCPHTTPResponse(status: 405, headers: [("Allow", "POST")]) }
    guard let body = await handle(request.body) else { return MCPHTTPResponse(status: 202) }
    return .json(body)
  }

  /// The `--mcp-config` document naming the server `zephyr`.
  public static func configJSON(endpoint: URL, token: String) -> JSONValue {
    [
      "mcpServers": [
        ClaudeRunConfiguration.serverName: [
          "type": "http", "url": .string(endpoint.absoluteString), "headers": ["Authorization": .string("Bearer \(token)")],
        ]
      ]
    ]
  }
}
