import Foundation
import Testing
import ZephyrKit

/// The MCP server round trip: start `zephyr-island mcp`, initialize, list the tools, call a few edits and queries,
/// and find the change saved in the design file.
struct IslandMCPTests {
  typealias T = IslandToolSupport

  @Test func anAgentEditsTheIslandOverMCP() throws {
    let design = try T.scratchDesign()
    defer { try? FileManager.default.removeItem(at: design.deletingLastPathComponent()) }
    func request(_ id: Int, _ method: String, _ params: String = "{}") -> String {
      #"{"jsonrpc":"2.0","id":\#(id),"method":"\#(method)","params":\#(params)}"#
    }
    func call(_ id: Int, _ tool: String, _ args: String) -> String {
      request(id, "tools/call", #"{"name":"\#(tool)","arguments":\#(args)}"#)
    }
    let messages = [
      request(1, "initialize", #"{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"1"}}"#),
      #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
      request(2, "tools/list"),
      call(3, "move_road_point", #"{"road":"Lakeside Road","index":2,"x":3.05,"y":1.0}"#),
      call(4, "add_junction", #"{"id":"mere-farm","name":"Mere Farm","x":2.0,"y":-0.4}"#),
      call(5, "add_road", #"{"name":"Mere Lane","class":"lane","from":"mere-end","to":"mere-farm","path":[[1.7,0.0]],"radius":90}"#),
      call(6, "add_landmark", #"{"kind":"chapel","name":"Mere chapel","point":[1.85,-0.15]}"#),
      call(7, "move_road_point", #"{"road":"Nowhere","index":0,"x":0,"y":0}"#),
      call(8, "validate", "{}"),
      call(9, "render", #"{"center":[1.9,0.2],"span":2,"size":200}"#),
      call(10, "add_landmark", #"{"kind":"beacon","name":"Spare","point":[2.1,-0.3]}"#),
      call(11, "undo", "{}"),
      request(12, "no/such"),
    ]
    let run = try T.run(["mcp", "--design", design.path], stdin: messages.joined(separator: "\n") + "\n")
    #expect(run.status == 0, "\(run.err)")
    let replies = try run.out.split(separator: "\n").map { try DesignJSON(parsing: String($0)) }
    // A reply for every request, none for the notification.
    #expect(replies.compactMap { $0["id"]?.number } == (1...12).map(Double.init))
    func reply(_ id: Int) -> DesignJSON? { replies.first { $0["id"]?.number == Double(id) } }
    func text(_ id: Int) throws -> DesignJSON {
      try DesignJSON(parsing: try #require(reply(id)?["result"]?["content"]?.array?.first?["text"]?.string))
    }

    #expect(reply(1)?["result"]?["serverInfo"]?["name"]?.string == "zephyr-island")
    let tools = try #require(reply(2)?["result"]?["tools"]?.array)
    #expect(tools.count == IslandCommand.all.count)
    let move = try #require(tools.first { $0["name"]?.string == "move_road_point" })
    #expect(move["inputSchema"]?["required"]?.array?.compactMap(\.string) == ["road", "index", "x", "y"])
    #expect(tools.allSatisfy { ($0["description"]?.string?.count ?? 0) > 10 && $0["inputSchema"]?["type"]?.string == "object" })

    for id in [3, 4, 5, 6] { #expect(try text(id)["ok"]?.bool == true, "call \(id)") }
    #expect(try text(5)["errors"]?.array?.isEmpty == true)
    #expect(reply(7)?["result"]?["isError"]?.bool == true)
    #expect(try text(7)["error"]?.string == "no road called Nowhere")
    #expect(try text(8)["ok"]?.bool == true)
    let image = try #require(reply(9)?["result"]?["content"]?.array?.first { $0["type"]?.string == "image" })
    #expect(image["mimeType"]?.string == "image/png")
    #expect(Data(base64Encoded: image["data"]?.string ?? "")?.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
    #expect(try text(11)["undone"]?.string == "add-landmark")
    #expect(reply(12)?["error"]?["code"]?.number == -32601)

    // Saved as it went: the edits are in the file, the undone one isn't.
    let saved = try IslandEditor(contentsOf: design)
    #expect(saved.document["roads"]?.array?.contains { $0["name"]?.string == "Mere Lane" } == true)
    #expect(saved.document["landmarks"]?.array?.contains { $0["name"]?.string == "Mere chapel" } == true)
    #expect(saved.document["landmarks"]?.array?.contains { $0["name"]?.string == "Spare" } == false)
    #expect(saved.text.contains("[[1.72, 0.72], [2.3, 0.74], [3.05, 1], [3.75, 1.5]"))
  }
}
