import Foundation
import Testing
@testable import ZephyrKit

/// The MCP plumbing the assistant's tools sit behind: JSON-RPC, the local HTTP transport and its token, and the change
/// log with its confirmation gate.
@MainActor
struct AssistantMCPTests {
  final class EchoTools: MCPToolProvider {
    let tools = [MCPTool(name: "echo", title: "Echo", description: "Echoes.", inputSchema: ["type": "object"])]
    func call(tool name: String, arguments: JSONValue) async -> MCPToolResult { .json(arguments) }
  }

  @Test func theDispatcherListsAndCallsToolsOverJSONRPC() async throws {
    let dispatcher = MCPDispatcher(provider: EchoTools(), instructions: "Zephyr")
    let initialize = try JSONValue.parse(try #require(await dispatcher.handle(Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#.utf8))))
    #expect(initialize["result"]?["protocolVersion"] == "2025-03-26")
    #expect(initialize["result"]?["serverInfo"]?["name"] == "zephyr")
    let list = try JSONValue.parse(try #require(await dispatcher.handle(Data(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#.utf8))))
    #expect(list["result"]?["tools"]?.arrayValue?.first?["name"] == "echo")
    let call = try JSONValue.parse(try #require(await dispatcher.handle(Data(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"echo","arguments":{"a":1}}}"#.utf8))))
    #expect(call["result"]?["content"]?.arrayValue?.first?["text"] == #"{"a":1}"#)
    let unknown = try JSONValue.parse(try #require(await dispatcher.handle(Data(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"rm"}}"#.utf8))))
    #expect(unknown["error"]?["code"] == -32602)
    #expect(await dispatcher.handle(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)) == nil)
  }

  @Test func onlyRequestsWithTheTokenReachTheTools() async throws {
    let dispatcher = MCPDispatcher(provider: EchoTools())
    let body = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#
    func request(_ auth: String?) throws -> MCPHTTPRequest {
      let head = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\n" + (auth.map { "Authorization: \($0)\r\n" } ?? "") + "Content-Length: \(body.utf8.count)\r\n\r\n"
      guard case .complete(let request, _) = MCPHTTPRequest.parse(Data((head + body).utf8)) else { throw CancellationError() }
      return request
    }
    #expect(await dispatcher.respond(to: try request(nil), token: "secret").status == 401)
    #expect(await dispatcher.respond(to: try request("Bearer guess"), token: "secret").status == 401)
    #expect(await dispatcher.respond(to: try request("Bearer secret"), token: "secret").status == 200)
    #expect(MCPHTTPRequest.parse(Data("POST /mcp HTTP/1.1\r\nContent-Length: 10\r\n\r\nabc".utf8)) == .incomplete)
    let config = MCPDispatcher.configJSON(endpoint: URL(string: "http://127.0.0.1:5000/mcp")!, token: "secret")
    #expect(config["mcpServers"]?["zephyr"]?["headers"]?["Authorization"] == "Bearer secret")
  }

  @Test func aChangeUndoesOnceAndADestructiveOneWaitsForTheRidersNextMessage() async throws {
    let log = AssistantChangeLog()
    var reverted = 0
    let id = log.record("Moved the long ride") { reverted += 1 }
    try await log.undo(id: id)
    try await log.undo(id: id)
    #expect(reverted == 1 && log.change(id: id)?.isUndone == true)

    let args: JSONValue = ["session_id": "s1"]
    let ask = try #require(log.confirmationNeeded(tool: "skip_session", args: args, token: nil, question: "Skip it?"))
    let code = try #require(ask.split(separator: "\"").dropFirst(3).first.map(String.init))
    var confirmed = args.objectValue ?? [:]
    confirmed["confirmation"] = .string(code)
    // The same turn can't confirm its own question.
    #expect(log.confirmationNeeded(tool: "skip_session", args: .object(confirmed), token: code, question: "Skip it?") != nil)
    log.noteUserMessage()
    #expect(log.confirmationNeeded(tool: "skip_session", args: .object(confirmed), token: code, question: "Skip it?") == nil)
    // A code is for exactly that call.
    #expect(log.confirmationNeeded(tool: "skip_session", args: ["session_id": "s2", "confirmation": .string(code)], token: code, question: "?") != nil)
  }

  @Test func zephyrLinksRoundTripAndComeOutOfAnswers() throws {
    let session = ZephyrLink.session(id: "5D1C-AB")
    #expect(ZephyrLink(url: session.url) == session)
    #expect(ZephyrLink(url: URL(string: "zephyr://connections/strava")!) == nil)
    #expect(ZephyrLink(url: URL(string: "zephyr://screen/nowhere")!) == nil)
    #expect(ZephyrLink(url: URL(string: "zephyr://screen/plan")!) == .screen("plan"))
    let markdown = "Do [Sweet spot](zephyr://session/a) then <zephyr://route/alpe-dhuez>, again [x](zephyr://session/a)."
    #expect(ZephyrLink.extract(from: markdown) == [.session(id: "a"), .route(id: "alpe-dhuez")])
  }
}
