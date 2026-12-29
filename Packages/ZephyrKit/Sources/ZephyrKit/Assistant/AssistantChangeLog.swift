import Foundation
import Observation

/// One change the assistant made, shown under its tool call with Undo.
nonisolated public struct AssistantChange: Identifiable, Hashable, Sendable {
  public let id: String
  public var summary: String
  public var isUndone: Bool
}

/// What the assistant changed, so each change shows with Undo, and the gate that holds destructive changes until the
/// rider has said yes in the chat, as Atrium's change log does. In memory: a change from before a relaunch is history.
@Observable
public final class AssistantChangeLog {
  private struct Entry {
    var change: AssistantChange
    var revert: () async throws -> Void
  }

  private var entries: [Entry] = []
  /// Messages the rider sent; a destructive change's yes must come after the question.
  @ObservationIgnored private var userTurns = 0
  @ObservationIgnored private var pending: [String: (key: String, turn: Int)] = [:]

  public init() {}

  /// Records a change that `revert` puts back, and returns its id for the tool result.
  public func record(_ summary: String, revert: @escaping () async throws -> Void) -> String {
    let id = UUID().uuidString.lowercased()
    entries.insert(Entry(change: AssistantChange(id: id, summary: summary, isUndone: false), revert: revert), at: 0)
    entries = Array(entries.prefix(100))
    return id
  }

  public func change(id: String) -> AssistantChange? { entries.first { $0.change.id == id }?.change }

  public func undo(id: String) async throws {
    guard let index = entries.firstIndex(where: { $0.change.id == id }), !entries[index].change.isUndone else { return }
    entries[index].change.isUndone = true
    do {
      try await entries[index].revert()
    } catch {
      if let index = entries.firstIndex(where: { $0.change.id == id }) { entries[index].change.isUndone = false }
      throw error
    }
  }

  /// Called for each message the rider sends to the assistant.
  public func noteUserMessage() { userTurns += 1 }

  /// nil when the rider already said yes to exactly this call in a later message; otherwise what Claude should do instead.
  public func confirmationNeeded(tool: String, args: JSONValue, token: String?, question: String) -> String? {
    var stripped = args.objectValue ?? [:]
    stripped["confirmation"] = nil
    let key = tool + JSONValue.object(stripped).encoded()
    if let token, let entry = pending[token], entry.key == key {
      if userTurns > entry.turn {
        pending[token] = nil
        return nil
      }
      return "Not done: the rider hasn't answered yet. Ask them \"\(question)\" and wait for their reply before calling \(tool) "
        + "again with confirmation \"\(token)\"."
    }
    let issued = String(UUID().uuidString.prefix(8)).lowercased()
    pending[issued] = (key, userTurns)
    return "Not done yet: this needs the rider's go-ahead. Ask them in one line: \"\(question)\" If they say yes, call \(tool) "
      + "again with the same arguments and confirmation \"\(issued)\". If they say no, leave it."
  }
}
