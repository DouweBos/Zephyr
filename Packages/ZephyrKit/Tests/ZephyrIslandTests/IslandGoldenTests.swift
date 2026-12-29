import Foundation
import Testing
import ZephyrKit

/// `zephyr-island` runs written as a transcript for the Rust port's parity tests (spec/composites/ride-engine.md):
/// `ride-engine/tests/golden/island/script.json` replayed on a scratch checkout, every reply, exit code and the saved
/// file recorded. `ZEPHYR_WRITE_GOLDENS=1` rewrites the transcript; otherwise this checks the committed one.
@Suite(.serialized)
struct IslandGoldenTests {
  typealias T = IslandToolSupport
  static let folder = T.folder.appendingPathComponent("../../../../ride-engine/tests/golden/island").standardizedFileURL
  static var writing: Bool { ProcessInfo.processInfo.environment["ZEPHYR_WRITE_GOLDENS"] == "1" }

  /// The fixture design in a checkout with two model files, as `IslandAssetCommandTests` makes them.
  static func checkout() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("island-golden-\(UUID().uuidString)")
    let models = root.appendingPathComponent("world/assets/models")
    for folder in ["animals", "props"] {
      try FileManager.default.createDirectory(at: models.appendingPathComponent(folder), withIntermediateDirectories: true)
    }
    try Data().write(to: root.appendingPathComponent("world/project.godot"))
    let goat = folder.appendingPathComponent("goat.glb"), crate = folder.appendingPathComponent("crate.glb")
    if writing {
      try IslandAssetCommandTests.glb(height: 1.1, triangles: 600).write(to: goat)
      try IslandAssetCommandTests.glb(height: 80, triangles: 300).write(to: crate)
    }
    try FileManager.default.copyItem(at: goat, to: models.appendingPathComponent("animals/goat.glb"))
    try FileManager.default.copyItem(at: crate, to: models.appendingPathComponent("props/crate.glb"))
    try FileManager.default.copyItem(at: T.fixture, to: root.appendingPathComponent("aeolia.json"))
    return root
  }

  /// The diff's hunks, without the temporary files' names and times.
  static func hunks(_ out: String) -> String {
    guard let json = try? DesignJSON(parsing: out), let text = json["diff"]?.string else { return out }
    let kept = text.split(separator: "\n", omittingEmptySubsequences: false).drop { !$0.hasPrefix("@@") }.joined(separator: "\n")
    return DesignJSON.object([("diff", .string(kept))]).compact + "\n"
  }

  @Test func theToolAnswersAsTheTranscriptRecords() throws {
    struct Step: Decodable { let args: [String]; let stdin: String?; let noDesign: Bool? }
    struct Script: Decodable { let steps: [Step] }
    let script = try JSONDecoder().decode(Script.self, from: Data(contentsOf: Self.folder.appendingPathComponent("script.json")))
    let root = try Self.checkout()
    defer { try? FileManager.default.removeItem(at: root) }
    let design = root.appendingPathComponent("aeolia.json").path
    func scrub(_ text: String) -> String {
      text.replacingOccurrences(of: "/private" + root.path, with: "<root>").replacingOccurrences(of: root.path, with: "<root>")
    }
    var steps: [[String: Any]] = []
    for step in script.steps {
      var args = step.args.map { $0.replacingOccurrences(of: "<root>", with: root.path) }
      if step.noDesign != true { args += ["--design", design] }
      let run = try T.run(args, stdin: step.stdin)
      let out = step.args.first == "diff" ? Self.hunks(run.out) : run.out
      steps.append(["args": step.args, "status": Int(run.status), "out": scrub(out), "err": scrub(run.err)])
    }
    let document: [String: Any] = ["steps": steps, "final": try String(contentsOf: URL(fileURLWithPath: design), encoding: .utf8)]
    let data = try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
    let url = Self.folder.appendingPathComponent("transcript.json")
    if Self.writing {
      try data.write(to: url)
      return
    }
    let committed = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary
    #expect(committed == (try JSONSerialization.jsonObject(with: data) as? NSDictionary),
            "ride-engine/tests/golden/island/transcript.json is stale: rerun with ZEPHYR_WRITE_GOLDENS=1")
  }
}
