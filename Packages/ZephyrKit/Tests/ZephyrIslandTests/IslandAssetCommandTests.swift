import Foundation
import Testing
import ZephyrKit

/// The asset commands from the CLI (`zephyr-island assets …`) and over MCP, on a checkout of a few model files.
@Suite(.serialized)
struct IslandAssetCommandTests {
  typealias T = IslandToolSupport

  /// A box `height` metres tall standing on its pivot.
  static func glb(height: Double, triangles: Int) -> Data {
    let json: [String: Any] = [
      "asset": ["version": "2.0"], "scenes": [["nodes": [0]]], "nodes": [["mesh": 0]],
      "meshes": [["primitives": [["attributes": ["POSITION": 0], "indices": 1]]]],
      "accessors": [["count": 8, "type": "VEC3", "componentType": 5126, "min": [-0.4, 0, -0.4], "max": [0.4, height, 0.4]],
                    ["count": triangles * 3, "type": "SCALAR", "componentType": 5125]],
    ]
    var text = try! JSONSerialization.data(withJSONObject: json)
    while text.count % 4 != 0 { text.append(0x20) }
    var out = Data("glTF".utf8)
    for v in [2, 20 + text.count, text.count, 0x4E4F_534A] { out.append(contentsOf: withUnsafeBytes(of: UInt32(v).littleEndian, Array.init)) }
    return out + text
  }

  /// A checkout with a goat that passes and a crate modelled in centimetres, plus a copy of the design.
  static func checkout() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("island-assets-\(UUID().uuidString)")
    let models = root.appendingPathComponent("world/assets/models")
    for folder in ["animals", "props"] {
      try FileManager.default.createDirectory(at: models.appendingPathComponent(folder), withIntermediateDirectories: true)
    }
    try Data().write(to: root.appendingPathComponent("world/project.godot"))
    try glb(height: 1.1, triangles: 600).write(to: models.appendingPathComponent("animals/goat.glb"))
    try glb(height: 80, triangles: 300).write(to: models.appendingPathComponent("props/crate.glb"))
    try FileManager.default.copyItem(at: T.fixture, to: root.appendingPathComponent("aeolia.json"))
    return root
  }

  @Test func theCLIListsShowsAndChecksAssets() throws {
    let root = try Self.checkout()
    defer { try? FileManager.default.removeItem(at: root) }
    let design = root.appendingPathComponent("aeolia.json").path
    let list = try T.run(["assets", "list", "--design", design, "--compact"])
    #expect(list.status == 0, "\(list.err)")
    let listed = try DesignJSON(parsing: list.out)
    #expect(listed["assets"]?.array?.compactMap { $0["id"]?.string } == ["animals/goat", "props/crate"])
    #expect(listed["codeModels"]?.string?.contains("models.zwl.gz") == true)

    let show = try DesignJSON(parsing: try T.run(["assets", "show", "animals/goat", "--design", design]).out)
    #expect(show["levels"]?.array?.first?["triangles"]?.number == 600)
    #expect(show["category"]?.string == "animals" && show["findings"]?.array?.isEmpty == true)

    let check = try T.run(["assets", "check", "--design", design, "--compact"])
    #expect(check.status == 3)
    let found = try DesignJSON(parsing: check.out)
    #expect(found["findings"]?.array?.compactMap { $0["code"]?.string } == ["scale"])
    #expect(try T.run(["assets", "check", "animals/goat", "--design", design]).status == 0)
    #expect(try T.run(["assets", "show", "goat-9", "--design", design]).status == 1)
    #expect(try T.run(["assets", "fly", "--design", design]).status == 2)
  }

  @Test func anAgentVetsAModelOverMCP() throws {
    let root = try Self.checkout()
    defer { try? FileManager.default.removeItem(at: root) }
    let messages = [
      #"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}"#,
      #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"assets_list","arguments":{"category":"props"}}}"#,
      #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"assets_check","arguments":{"id":"props/crate"}}}"#,
    ]
    let run = try T.run(["mcp", "--design", root.appendingPathComponent("aeolia.json").path], stdin: messages.joined(separator: "\n") + "\n")
    let replies = try run.out.split(separator: "\n").map { try DesignJSON(parsing: String($0)) }
    let names = replies.first?["result"]?["tools"]?.array?.compactMap { $0["name"]?.string } ?? []
    #expect(["assets_list", "assets_show", "assets_check", "assets_snapshot"].allSatisfy(names.contains))
    func text(_ k: Int) throws -> DesignJSON {
      try DesignJSON(parsing: try #require(replies[k]["result"]?["content"]?.array?.first?["text"]?.string))
    }
    #expect(try text(1)["assets"]?.array?.compactMap { $0["id"]?.string } == ["props/crate"])
    #expect(try text(2)["ok"]?.bool == false)
    #expect(try text(2)["findings"]?.array?.first?["message"]?.string?.contains("80.0 m tall") == true)
  }
}
