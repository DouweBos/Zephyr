import Foundation
import Testing
import ZephyrKit

/// The `zephyr-island` CLI against goldens: a scripted change (a bend moved, a lane added, a landmark placed) saves
/// exactly the expected lines, answers in stable JSON, and undoes between runs.
@Suite(.serialized)
struct IslandCLITests {
  typealias T = IslandToolSupport

  @Test func aScriptedChangeSavesTheExpectedLines() throws {
    let design = try T.scratchDesign()
    defer { try? FileManager.default.removeItem(at: design.deletingLastPathComponent()) }
    let script: [[String]] = [
      ["move-road-point", "road=Ridgeway", "index=0", "x=-3.25", "y=1.35"],
      ["add-junction", "id=hawthorn-farm", "name=Hawthorn Farm", "x=-2.55", "y=0.75"],
      ["add-road", "name=Farm Lane", "class=lane", "from=hawthorn", "to=hawthorn-farm", "path=[[-3.0,0.55]]", "radius=80"],
      ["add-landmark", "kind=windmill", "name=Hawthorn mill", "point=[-2.75,0.95]", "heading=0"],
    ]
    var replies: [String] = []
    for line in script {
      let run = try T.run(line + ["--design", design.path, "--compact"])
      #expect(run.status == 0, "\(line[0]): \(run.err)")
      replies.append(T.stable(try DesignJSON(parsing: run.out)).compact)
    }
    try T.matchGolden(replies.joined(separator: "\n") + "\n", "scripted-change.jsonl")
    let diff = try T.run(["diff", "--design", design.path, "--compact"])
    let text = try #require(try DesignJSON(parsing: diff.out)["diff"]?.string)
    // Without the temporary files' names and times.
    let hunks = text.split(separator: "\n", omittingEmptySubsequences: false).drop { !$0.hasPrefix("@@") }.joined(separator: "\n")
    try T.matchGolden(hunks, "scripted-change.diff")
    // The world reads the result.
    let editor = try IslandEditor(contentsOf: design)
    #expect(try editor.preview().road(named: "Farm Lane") != nil)
    #expect(IslandValidation.errors(IslandValidation.check(editor)).isEmpty)
  }

  @Test func undoAndRedoWorkBetweenRuns() throws {
    let design = try T.scratchDesign()
    defer { try? FileManager.default.removeItem(at: design.deletingLastPathComponent()) }
    let original = try String(contentsOf: design, encoding: .utf8)
    try T.run(["move-junction", "junction=hawthorn", "x=-3.3", "y=0.25", "--design", design.path])
    let moved = try String(contentsOf: design, encoding: .utf8)
    #expect(moved != original)
    let undo = try T.run(["undo", "--design", design.path, "--compact"])
    #expect(try DesignJSON(parsing: undo.out)["undone"]?.string == "move-junction")
    #expect(try String(contentsOf: design, encoding: .utf8) == original)
    try T.run(["redo", "--design", design.path])
    #expect(try String(contentsOf: design, encoding: .utf8) == moved)
  }

  @Test func aDryRunSavesNothing() throws {
    let design = try T.scratchDesign()
    defer { try? FileManager.default.removeItem(at: design.deletingLastPathComponent()) }
    let run = try T.run(["remove-road", "road=Fort Street", "--dry-run", "--design", design.path, "--compact"])
    let reply = try DesignJSON(parsing: run.out)
    #expect(reply["saved"]?.isNull == true)
    #expect(reply["errors"]?.array?.contains { $0["code"]?.string == "route-broken" } == true)
    #expect(try String(contentsOf: design, encoding: .utf8) == (try String(contentsOf: T.fixture, encoding: .utf8)))
  }

  @Test func argumentsComeAsJSONOrKeyValues() throws {
    let design = try T.scratchDesign()
    defer { try? FileManager.default.removeItem(at: design.deletingLastPathComponent()) }
    let viaJSON = try T.run(["set-town", "--args", #"{"junction": "col", "kind": "hamlet"}"#, "--design", design.path])
    #expect(viaJSON.status == 0)
    let viaStdin = try T.run(["remove-town", "--args", "-", "--design", design.path], stdin: #"{"junction": "col"}"#)
    #expect(viaStdin.status == 0)
    #expect(try String(contentsOf: design, encoding: .utf8) == (try String(contentsOf: T.fixture, encoding: .utf8)))
  }

  @Test func failuresSayWhyAndExitNonZero() throws {
    let design = try T.scratchDesign()
    defer { try? FileManager.default.removeItem(at: design.deletingLastPathComponent()) }
    let bad = try T.run(["move-road-point", "road=Nowhere Road", "index=0", "x=0", "y=0", "--design", design.path, "--compact"])
    #expect(bad.status == 1)
    #expect(try DesignJSON(parsing: bad.out)["error"]?.string == "no road called Nowhere Road")
    #expect(try T.run(["fly", "--design", design.path]).status == 2)
    #expect(try T.run(["validate", "--design", design.path]).status == 0)
    try T.run(["remove-road", "road=Fort Street", "--design", design.path])
    #expect(try T.run(["validate", "--design", design.path]).status == 3)
  }

  @Test func queriesAnswerAndRenderDrawsAPNG() throws {
    let design = try T.scratchDesign()
    defer { try? FileManager.default.removeItem(at: design.deletingLastPathComponent()) }
    let routes = try DesignJSON(parsing: try T.run(["routes", "--design", design.path, "--compact"]).out)
    #expect(routes.array?.count == 33)
    let road = try DesignJSON(parsing: try T.run(["show-road", "road=Chapel Wall", "--design", design.path, "--compact"]).out)
    #expect(road["segments"]?.array?.first?.string == "chapel-wall")
    let profile = try DesignJSON(parsing: try T.run(["profile", "route=harbour-crit", "step=50", "--design", design.path, "--compact"]).out)
    #expect((profile["points"]?.array?.count ?? 0) > 70)
    let png = design.deletingLastPathComponent().appendingPathComponent("map.png").path
    let render = try T.run(["render", "out=\(png)", "center=[-3,0.6]", "span=3", "size=300", "--design", design.path])
    #expect(render.status == 0)
    let data = try Data(contentsOf: URL(fileURLWithPath: png))
    #expect(data.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
  }

  @Test func helpListsEveryCommandWithItsSchema() throws {
    let help = try T.run(["help"])
    for command in IslandCommand.all { #expect(help.out.contains(command.name), "\(command.name)") }
    let one = try DesignJSON(parsing: try T.run(["help", "move-road-point"]).out)
    #expect(one["args"]?["required"]?.array?.compactMap(\.string) == ["road", "index", "x", "y"])
  }
}
