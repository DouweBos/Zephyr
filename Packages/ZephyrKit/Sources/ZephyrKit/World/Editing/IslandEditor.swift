import Foundation

/// Aeolia's design open for editing: the document as `aeolia.json` holds it, the edits made to it with undo and redo,
/// and what they do to the island (`IslandPreview`, `IslandValidation`). The editor window, the `zephyr-island` CLI
/// and its MCP server all drive one of these.
nonisolated public struct IslandEditor: Sendable {
  public struct EditError: Error, LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
  }

  /// The design as it stands.
  public private(set) var document: DesignJSON
  /// The design as it was opened: the routes it resolved are the ones an edit can break.
  public let baseline: DesignJSON
  public private(set) var undoStack: [(edit: IslandEdit, before: DesignJSON)] = []
  /// Undone edits, each with the design they made.
  public private(set) var redoStack: [(edit: IslandEdit, after: DesignJSON)] = []

  /// Opens a design; `baseline` is the design to measure what's broken against, if not this one.
  public init(text: String, baseline: String? = nil) throws {
    let document = try DesignJSON(parsing: text)
    _ = try Self.decode(document)
    self.document = document
    self.baseline = try baseline.map { try DesignJSON(parsing: $0) } ?? document
  }

  public init(contentsOf url: URL) throws {
    try self.init(text: String(contentsOf: url, encoding: .utf8))
  }

  /// The island as shipped in ZephyrKit.
  public static func shipped() throws -> IslandEditor {
    guard let url = AeoliaDesign.bundledURL else { throw EditError("aeolia.json is missing from ZephyrKit's resources") }
    return try IslandEditor(contentsOf: url)
  }

  /// The file to save: unedited parts exactly as they were written.
  public var text: String { document.fileText() }
  public var canUndo: Bool { !undoStack.isEmpty }
  public var canRedo: Bool { !redoStack.isEmpty }
  public var isEdited: Bool { document != baseline }

  public func save(to url: URL) throws {
    try Data(text.utf8).write(to: url, options: .atomic)
  }

  /// Makes the edit, or throws and leaves the design as it was when it can't be made or the design wouldn't read.
  public mutating func apply(_ edit: IslandEdit) throws {
    var next = document
    try Self.apply(edit, to: &next)
    do { _ = try Self.decode(next) } catch { throw EditError("the design wouldn't load after \(edit.command): \(error)") }
    undoStack.append((edit, document))
    redoStack.removeAll()
    document = next
  }

  /// Several edits as one: all made, or none.
  public mutating func apply(_ edits: [IslandEdit]) throws {
    var copy = self
    for (k, edit) in edits.enumerated() {
      do { try copy.apply(edit) } catch { throw EditError("edit \(k + 1) (\(edit.command)): \(error.localizedDescription)") }
    }
    self = copy
  }

  @discardableResult public mutating func undo() -> IslandEdit? {
    guard let last = undoStack.popLast() else { return nil }
    redoStack.append((edit: last.edit, after: document))
    document = last.before
    return last.edit
  }

  @discardableResult public mutating func redo() -> IslandEdit? {
    guard let next = redoStack.popLast() else { return nil }
    undoStack.append((edit: next.edit, before: document))
    document = next.after
    return next.edit
  }

  /// Carries undo and redo over from a journal (the CLI keeps one between runs): each edit with the design before it,
  /// each undone one with the design it made.
  public mutating func restore(undo: [(IslandEdit, DesignJSON)], redo: [(IslandEdit, DesignJSON)]) {
    undoStack = undo.map { (edit: $0.0, before: $0.1) }
    redoStack = redo.map { (edit: $0.0, after: $0.1) }
  }

  static func decode(_ document: DesignJSON) throws -> AeoliaDesign {
    try JSONDecoder().decode(AeoliaDesign.self, from: Data(document.format(keepRaw: false).utf8))
  }
}
