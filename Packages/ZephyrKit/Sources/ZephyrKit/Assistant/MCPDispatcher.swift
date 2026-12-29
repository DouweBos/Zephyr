import Foundation

/// One tool as Claude sees it: name, description and input schema, and whether it changes anything.
nonisolated public struct MCPTool: Hashable, Sendable {
  public var name: String
  public var title: String
  public var description: String
  public var inputSchema: JSONValue
  /// True for tools that change the plan or the app, so clients can tell reads from writes.
  public var isDestructive: Bool

  public init(name: String, title: String, description: String, inputSchema: JSONValue, isDestructive: Bool = false) {
    self.name = name
    self.title = title
    self.description = description
    self.inputSchema = inputSchema
    self.isDestructive = isDestructive
  }

  var json: JSONValue {
    [
      "name": .string(name), "title": .string(title), "description": .string(description), "inputSchema": inputSchema,
      "annotations": [
        "title": .string(title), "readOnlyHint": .bool(!isDestructive), "destructiveHint": .bool(isDestructive),
        "openWorldHint": false,
      ],
    ]
  }
}

nonisolated public struct MCPToolResult: Hashable, Sendable {
  public var text: String
  public var isError: Bool

  public init(text: String, isError: Bool = false) {
    self.text = text
    self.isError = isError
  }

  public static func json(_ value: JSONValue) -> MCPToolResult { MCPToolResult(text: value.encoded()) }
  public static func error(_ message: String) -> MCPToolResult { MCPToolResult(text: message, isError: true) }
}

/// What the server exposes. Zephyr's tools live on the main actor, next to the stores they read.
public protocol MCPToolProvider: AnyObject {
  var tools: [MCPTool] { get }
  func call(tool name: String, arguments: JSONValue) async -> MCPToolResult
}

/// MCP's JSON-RPC methods (initialize, tools/list, tools/call, ping) over any transport; the local HTTP server feeds it.
public struct MCPDispatcher {
  public static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

  let provider: any MCPToolProvider
  let serverVersion: String
  let instructions: String?

  public init(provider: any MCPToolProvider, serverVersion: String = "1.0", instructions: String? = nil) {
    self.provider = provider
    self.serverVersion = serverVersion
    self.instructions = instructions
  }

  /// A JSON-RPC body in, the response body out; nil when every message was a notification (HTTP 202).
  public func handle(_ body: Data) async -> Data? {
    guard let message = try? JSONValue.parse(body) else {
      return Self.encode(Self.error(id: .null, code: -32700, message: "Parse error"))
    }
    if let batch = message.arrayValue {
      var responses: [JSONValue] = []
      for item in batch { if let response = await respond(to: item) { responses.append(response) } }
      return responses.isEmpty ? nil : Self.encode(.array(responses))
    }
    return await respond(to: message).map(Self.encode)
  }

  func respond(to message: JSONValue) async -> JSONValue? {
    guard let method = message["method"]?.stringValue else {
      return message["id"] == nil ? nil : Self.error(id: message["id"] ?? .null, code: -32600, message: "Invalid Request")
    }
    guard let id = message["id"] else { return nil }
    let params = message["params"] ?? .object([:])
    switch method {
    case "initialize":
      let requested = params["protocolVersion"]?.stringValue ?? Self.supportedVersions[0]
      var result: [String: JSONValue] = [
        "protocolVersion": .string(Self.supportedVersions.contains(requested) ? requested : Self.supportedVersions[0]),
        "capabilities": ["tools": ["listChanged": false]],
        "serverInfo": ["name": .string(ClaudeRunConfiguration.serverName), "title": "Zephyr", "version": .string(serverVersion)],
      ]
      if let instructions { result["instructions"] = .string(instructions) }
      return Self.success(id: id, result: .object(result))
    case "ping":
      return Self.success(id: id, result: .object([:]))
    case "tools/list":
      return Self.success(id: id, result: ["tools": .array(provider.tools.map(\.json))])
    case "tools/call":
      guard let name = params["name"]?.stringValue else { return Self.error(id: id, code: -32602, message: "Missing tool name") }
      guard provider.tools.contains(where: { $0.name == name }) else {
        return Self.error(id: id, code: -32602, message: "Unknown tool: \(name)")
      }
      let result = await provider.call(tool: name, arguments: params["arguments"] ?? .object([:]))
      return Self.success(id: id, result: ["content": [["type": "text", "text": .string(result.text)]], "isError": .bool(result.isError)])
    default:
      return Self.error(id: id, code: -32601, message: "Method not found: \(method)")
    }
  }

  static func success(id: JSONValue, result: JSONValue) -> JSONValue { ["jsonrpc": "2.0", "id": id, "result": result] }

  static func error(id: JSONValue, code: Int, message: String) -> JSONValue {
    ["jsonrpc": "2.0", "id": id, "error": ["code": .number(Double(code)), "message": .string(message)]]
  }

  static func encode(_ value: JSONValue) -> Data { Data(value.encoded().utf8) }
}
