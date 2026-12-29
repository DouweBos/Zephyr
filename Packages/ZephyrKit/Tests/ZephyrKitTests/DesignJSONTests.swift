import Foundation
import Testing
@testable import ZephyrKit

/// The island editor's JSON: key order and unedited text kept, edits laid out as `aeolia.json` is.
struct DesignJSONTests {
  @Test func untouchedTextIsWrittenBackByteForByte() throws {
    let text = "{\n  \"b\": [1.0,  2],\n  \"a\": {\"x\": \"caf\\u00e9 \\\"q\\\"\"}\n}"
    let doc = try DesignJSON(parsing: text)
    #expect(doc.format() == text)
    #expect(doc["a"]?["x"]?.string == "café \"q\"")
    #expect(doc.members?.map(\.key) == ["b", "a"])
  }

  @Test func anEditRewritesOnlyWhatChanged() throws {
    var doc = try DesignJSON(parsing: "{\n  \"keep\": [1.0,  2],\n  \"edit\": [3, 4]\n}")
    try doc.modify([.key("edit"), .index(1)]) { $0 = .number(4.25) }
    // The short object now fits a line; its unedited member keeps its own spacing.
    #expect(doc.format() == "{\"keep\": [1.0,  2], \"edit\": [3, 4.25]}")
  }

  @Test func longPointListsWrapAndObjectsBreakAMemberALine() throws {
    let points = DesignJSON.array((0..<20).map { .numbers([Double($0) + 0.125, -Double($0)]) })
    let doc = DesignJSON.object([("name", .string("Long")), ("polygon", points)])
    let text = doc.format()
    #expect(text.hasPrefix("{\n  \"name\": \"Long\",\n  \"polygon\": [\n    [0.125, 0], [1.125, -1],"))
    #expect(text.split(separator: "\n").allSatisfy { $0.count <= DesignJSON.width })
    #expect(try DesignJSON(parsing: text) == doc)
    #expect(DesignJSON.object([("x", .number(1)), ("y", .number(-0.00004))]).format() == "{\"x\": 1, \"y\": 0}")
  }

  @Test func brokenJSONSaysWhere() {
    #expect(throws: DesignJSON.ParseError.self) { try DesignJSON(parsing: "{\"a\": [1, 2}") }
    #expect(throws: DesignJSON.ParseError.self) { try DesignJSON(parsing: "[1] x") }
  }
}
