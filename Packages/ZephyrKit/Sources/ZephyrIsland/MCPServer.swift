import Foundation
import ZephyrKit

/// The island editor as an MCP server over stdio: newline-delimited JSON-RPC 2.0, one tool per `IslandCommand`.
public final class IslandMCPServer {
  public static let protocolVersion = "2025-06-18"
  static let instructions = """
    Edits Aeolia, Zephyr Ride's island, through its design file (aeolia.json). Positions are km (x east, y north from the \
    island's centre); heights, widths and radii metres. Start with summary, list and render (it returns an image) to see \
    the island; every edit is saved straight away and answers with the errors it left, new issues and the routes it \
    changed. Keep validate clean: roads joined and on land, grades within limits (walls 14% at most), all routes \
    resolving, climbs climbing. Undo and redo step back and forth; batch makes several edits all or none. The assets_ tools \
    list, vet (budgets, levels of detail, scale, pivot) and render the world's smaller models, code-built or modelled files.
    """

  let tool: IslandTool

  public init(tool: IslandTool) { self.tool = tool }

  /// Serves until stdin closes.
  public func serve(input: FileHandle = .standardInput, output: FileHandle = .standardOutput) {
    var buffer = Data()
    while true {
      let chunk = input.availableData
      if chunk.isEmpty { break }
      buffer.append(chunk)
      while let newline = buffer.firstIndex(of: 0x0A) {
        let line = buffer[buffer.startIndex..<newline]
        buffer = Data(buffer[buffer.index(after: newline)...])
        guard let reply = handle(String(decoding: line, as: UTF8.self)) else { continue }
        output.write(Data((reply + "\n").utf8))
      }
    }
  }

  /// The reply to one message, or nil for a notification.
  public func handle(_ line: String) -> String? {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    guard let message = try? DesignJSON(parsing: trimmed) else { return error(id: .null, code: -32700, "parse error") }
    guard let method = message["method"]?.string else { return error(id: message["id"] ?? .null, code: -32600, "invalid request") }
    guard let id = message["id"], !id.isNull else { return nil }
    let params = message["params"] ?? .object([])
    switch method {
    case "initialize":
      let version = params["protocolVersion"]?.string ?? Self.protocolVersion
      return result(id: id, .object([
        ("protocolVersion", .string(version)),
        ("capabilities", .object([("tools", .object([("listChanged", .bool(false))]))])),
        ("serverInfo", .object([("name", .string("zephyr-island")), ("version", .string("1.0"))])),
        ("instructions", .string(Self.instructions)),
      ]))
    case "ping":
      return result(id: id, .object([]))
    case "tools/list":
      return result(id: id, .object([("tools", .array(Self.tools))]))
    case "tools/call":
      guard let name = params["name"]?.string, IslandCommand.named(name) != nil else {
        return error(id: id, code: -32602, "unknown tool \(params["name"]?.string ?? "")")
      }
      let output = tool.run(name, args: params["arguments"] ?? .object([]))
      var content: [DesignJSON] = [.object([("type", .string("text")), ("text", .string(output.json.compact))])]
      if let png = output.png {
        content.append(.object([("type", .string("image")), ("data", .string(png.base64EncodedString())), ("mimeType", .string("image/png"))]))
      }
      return result(id: id, .object([("content", .array(content)), ("isError", .bool(output.isError))]))
    default:
      return error(id: id, code: -32601, "no method \(method)")
    }
  }

  /// Every command as an MCP tool.
  public static var tools: [DesignJSON] {
    IslandCommand.all.map { command in
      var tool = DesignJSON.object([("name", .string(command.toolName)), ("description", .string(command.summary)),
                                    ("inputSchema", command.schema)])
      let readOnly = command.kind == .query || command.kind == .asset || command.name == "history"
      tool["annotations"] = .object([("readOnlyHint", .bool(readOnly)), ("destructiveHint", .bool(command.name.hasPrefix("remove")))])
      return tool
    }
  }

  func result(id: DesignJSON, _ value: DesignJSON) -> String {
    DesignJSON.object([("jsonrpc", .string("2.0")), ("id", id), ("result", value)]).compact
  }

  func error(id: DesignJSON, code: Int, _ message: String) -> String {
    DesignJSON.object([("jsonrpc", .string("2.0")), ("id", id),
                       ("error", .object([("code", .number(Double(code))), ("message", .string(message))]))]).compact
  }
}
