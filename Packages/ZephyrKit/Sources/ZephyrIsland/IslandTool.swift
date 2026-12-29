import Foundation
import ZephyrKit

/// A design file open in the island editor's CLI or MCP server: runs any command from `IslandCommand.all` and answers
/// with JSON (and a PNG for `render`). Edits are saved straight away unless asked not to.
public final class IslandTool {
  public struct Output {
    public var json: DesignJSON
    public var png: Data?
    public var isError = false
  }

  public let designURL: URL
  public private(set) var editor: IslandEditor
  /// The CLI keeps undo and redo here between runs; the MCP server keeps them in memory.
  let journalURL: URL?
  let autosave: Bool
  public let assets: AssetTool

  public init(designURL: URL, journal: Bool, autosave: Bool = true) throws {
    self.designURL = designURL.standardizedFileURL
    self.autosave = autosave
    assets = AssetTool(repository: AssetLocations.repository(from: designURL.deletingLastPathComponent())
      ?? AssetLocations.repository(from: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)))
    journalURL = journal ? Self.journalURL(for: self.designURL) : nil
    editor = try Self.open(self.designURL, journal: journalURL)
  }

  /// The design file to edit: the one named, `ZEPHYR_ISLAND_DESIGN`, or the repository's own, found from `start` up.
  public static func defaultDesign(from start: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)) -> URL? {
    if let path = ProcessInfo.processInfo.environment["ZEPHYR_ISLAND_DESIGN"] { return URL(fileURLWithPath: path) }
    var folder = start.standardizedFileURL
    while true {
      let candidate = folder.appendingPathComponent("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json")
      if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
      let parent = folder.deletingLastPathComponent()
      if parent.path == folder.path { return nil }
      folder = parent
    }
  }

  public func run(_ name: String, args: DesignJSON = .object([]), dryRun: Bool = false) -> Output {
    do {
      return try perform(name, args: args, dryRun: dryRun)
    } catch {
      return Output(json: .object([("ok", .bool(false)), ("error", .string(error.localizedDescription))]), isError: true)
    }
  }

  func perform(_ name: String, args: DesignJSON, dryRun: Bool) throws -> Output {
    guard let command = IslandCommand.named(name) else {
      throw IslandEditor.EditError("no command \(name); run `zephyr-island help` for the list")
    }
    switch command.kind {
    case .edit:
      let edit = try IslandEdit(command: command.name, args: args)
      return try change(dryRun: dryRun) { try $0.apply(edit) } describe: { _ in
        [("edit", .object([("command", .string(edit.command)), ("args", edit.args)]))]
      }
    case .session:
      return try session(command.name, args: args, dryRun: dryRun)
    case .asset:
      return try assets.run(command.name, args: args)
    case .query:
      switch command.name {
      case "render":
        let (png, info) = try IslandRenderer.render(editor, args: args)
        var json = info
        let out = args["out"]?.string ?? Self.temporaryPNG()
        try png.write(to: URL(fileURLWithPath: out))
        json["out"] = .string(out)
        return Output(json: json, png: png)
      case "diff":
        return Output(json: .object([("diff", .string(try diff()))]))
      default:
        return Output(json: try IslandQueries.run(command.name, args: args, editor: editor))
      }
    }
  }

  func session(_ name: String, args: DesignJSON, dryRun: Bool) throws -> Output {
    switch name {
    case "batch":
      guard let list = args["edits"]?.array else { throw IslandEditor.EditError("batch needs edits: [{\"command\": …, \"args\": {…}}]") }
      let edits = try list.enumerated().map { k, item -> IslandEdit in
        guard let name = item["command"]?.string else { throw IslandEditor.EditError("edit \(k + 1) has no command") }
        return try IslandEdit(command: name, args: item["args"] ?? .object([]))
      }
      return try change(dryRun: dryRun) { try $0.apply(edits) } describe: { _ in [("edits", .number(Double(edits.count)))] }
    case "undo", "redo":
      guard name == "undo" ? editor.canUndo : editor.canRedo else { throw IslandEditor.EditError("nothing to \(name)") }
      return try change(dryRun: dryRun) { editor in
        if name == "undo" { editor.undo() } else { editor.redo() }
      } describe: { editor in
        let edit = name == "undo" ? editor.redoStack.last?.edit : editor.undoStack.last?.edit
        return [(name == "undo" ? "undone" : "redone", .string(edit?.command ?? ""))]
      }
    case "history":
      return Output(json: .object([("undo", .array(editor.undoStack.map { Self.entry($0.edit) })),
                                   ("redo", .array(editor.redoStack.map { Self.entry($0.edit) }))]))
    case "save":
      let url = args["out"]?.string.map { URL(fileURLWithPath: $0) } ?? designURL
      try editor.save(to: url)
      if url == designURL { try writeJournal() }
      return Output(json: .object([("ok", .bool(true)), ("saved", .string(url.path))]))
    case "reload":
      if let journalURL { try? FileManager.default.removeItem(at: journalURL) }
      editor = try IslandEditor(contentsOf: designURL)
      return Output(json: .object([("ok", .bool(true)), ("reloaded", .string(designURL.path))]))
    default:
      throw IslandEditor.EditError("no command \(name)")
    }
  }

  /// Makes a change, saves it (unless a dry run or autosave is off) and answers with what it did to routes and problems.
  func change(dryRun: Bool, _ body: (inout IslandEditor) throws -> Void,
              describe: (IslandEditor) -> [(String, DesignJSON)]) throws -> Output {
    let before = editor
    var after = editor
    try body(&after)
    var json = DesignJSON.object([("ok", .bool(true))] + describe(after))
    let saves = !dryRun && autosave
    if saves {
      try after.save(to: designURL)
      json["saved"] = .string(designURL.path)
    } else {
      json["saved"] = .null
    }
    if !dryRun { editor = after }
    if saves { try writeJournal() }
    for member in IslandQueries.changes(from: before, to: after).members ?? [] { json[member.key] = member.value }
    return Output(json: json)
  }

  func diff() throws -> String {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-island-diff-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let a = folder.appendingPathComponent("opened.json"), b = folder.appendingPathComponent("edited.json")
    try editor.baseline.fileText().write(to: a, atomically: true, encoding: .utf8)
    try editor.text.write(to: b, atomically: true, encoding: .utf8)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/diff")
    process.arguments = ["-u", a.path, b.path]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
  }

  static func entry(_ edit: IslandEdit) -> DesignJSON {
    .object([("command", .string(edit.command)), ("args", edit.args)])
  }

  static func temporaryPNG() -> String {
    FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-island-\(UUID().uuidString.prefix(8)).png").path
  }

  // MARK: Journal

  static func journalURL(for design: URL) -> URL {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in design.path.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
    return FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-island").appendingPathComponent(String(hash, radix: 16) + ".json")
  }

  /// The design with the undo and redo the journal holds, if the file is still as the journal last left it.
  static func open(_ url: URL, journal: URL?) throws -> IslandEditor {
    let text = try String(contentsOf: url, encoding: .utf8)
    guard let journal, let saved = try? String(contentsOf: journal, encoding: .utf8), let j = try? DesignJSON(parsing: saved),
          j["head"]?.string == text else { return try IslandEditor(text: text) }
    func entries(_ key: String, _ field: String) throws -> [(IslandEdit, DesignJSON)] {
      try (j[key]?.array ?? []).map { e in
        (try IslandEdit(command: e["command"]?.string ?? "", args: e["args"] ?? .object([])), try DesignJSON(parsing: e[field]?.string ?? ""))
      }
    }
    var editor = try IslandEditor(text: text, baseline: j["opened"]?.string)
    editor.restore(undo: try entries("undo", "before"), redo: try entries("redo", "after"))
    return editor
  }

  func writeJournal() throws {
    guard let journalURL else { return }
    try FileManager.default.createDirectory(at: journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    let undo = editor.undoStack.suffix(50).map { e in
      var entry = Self.entry(e.edit)
      entry["before"] = .string(e.before.fileText())
      return entry
    }
    let redo = editor.redoStack.map { e in
      var entry = Self.entry(e.edit)
      entry["after"] = .string(e.after.fileText())
      return entry
    }
    let j = DesignJSON.object([("design", .string(designURL.path)), ("head", .string(editor.text)),
                               ("opened", .string(editor.baseline.fileText())), ("undo", .array(undo)), ("redo", .array(redo))])
    try j.compact.write(to: journalURL, atomically: true, encoding: .utf8)
  }
}
