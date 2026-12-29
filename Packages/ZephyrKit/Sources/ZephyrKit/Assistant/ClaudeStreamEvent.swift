import Foundation

/// How a turn ended: the session to resume, its cost and whether it failed.
nonisolated public struct ClaudeRunSummary: Hashable, Sendable {
  public var sessionID: String?
  public var isError: Bool
  /// The final answer text, or the error message when `isError`.
  public var result: String?
  public var costUSD: Double?
  public var durationMS: Int?
  public var outcome: ClaudeAuthOutcome

  public init(
    sessionID: String? = nil, isError: Bool = false, result: String? = nil, costUSD: Double? = nil, durationMS: Int? = nil,
    outcome: ClaudeAuthOutcome = .ok
  ) {
    self.sessionID = sessionID
    self.isError = isError
    self.result = result
    self.costUSD = costUSD
    self.durationMS = durationMS
    self.outcome = outcome
  }
}

/// The CLI's `--output-format stream-json` lines, reduced to what the assistant's transcript shows.
nonisolated public enum ClaudeStreamEvent: Hashable, Sendable {
  /// `system/init`: the session to `--resume` next turn.
  case started(sessionID: String, model: String?)
  /// One assistant text block.
  case text(String)
  case toolUse(id: String, name: String, input: JSONValue)
  case toolResult(toolUseID: String, content: String, isError: Bool)
  /// The CLI flagged the account (`assistant.error`): out of quota or signed out.
  case accountIssue(ClaudeAuthOutcome)
  case completed(ClaudeRunSummary)
}

nonisolated public enum ClaudeStreamParser {
  /// Events in one line; empty for lines the transcript doesn't show (hooks, partial deltas, unknown types).
  public static func events(fromLine line: String) -> [ClaudeStreamEvent] {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("{"), let message = try? JSONValue.parse(trimmed) else { return [] }
    switch message["type"]?.stringValue {
    case "system":
      guard message["subtype"]?.stringValue == "init", let session = message["session_id"]?.stringValue else { return [] }
      return [.started(sessionID: session, model: message["model"]?.stringValue)]
    case "assistant":
      // Subagent chatter carries a parent tool use; the transcript shows only the top level.
      if let parent = message["parent_tool_use_id"], parent != .null { return [] }
      var events = contentEvents(message["message"]?["content"])
      let outcome = ClaudeAuthOutcome.classify(streamLine: trimmed)
      if outcome != .unknown { events.append(.accountIssue(outcome)) }
      return events
    case "user":
      if let parent = message["parent_tool_use_id"], parent != .null { return [] }
      return contentEvents(message["message"]?["content"]).filter {
        if case .toolResult = $0 { return true }
        return false
      }
    case "result":
      return [.completed(summary(from: message, line: trimmed))]
    default:
      return []
    }
  }

  /// `system/session_state_changed`'s state (`running`, `idle`, `requires_action`), when the CLI is asked to emit it.
  public static func sessionState(_ line: String) -> String? {
    guard line.contains("\"session_state_changed\""),
      let message = try? JSONValue.parse(line.trimmingCharacters(in: .whitespacesAndNewlines)),
      message["type"]?.stringValue == "system", message["subtype"]?.stringValue == "session_state_changed"
    else { return nil }
    return message["state"]?.stringValue
  }

  public static func summary(from message: JSONValue, line: String) -> ClaudeRunSummary {
    let isError = message["is_error"]?.boolValue == true || (message["subtype"]?.stringValue ?? "success") != "success"
    let outcome = ClaudeAuthOutcome.classify(streamLine: line)
    return ClaudeRunSummary(
      sessionID: message["session_id"]?.stringValue, isError: isError, result: message["result"]?.stringValue,
      costUSD: message["total_cost_usd"]?.doubleValue, durationMS: message["duration_ms"]?.intValue,
      outcome: isError ? outcome : .ok)
  }

  private static func contentEvents(_ content: JSONValue?) -> [ClaudeStreamEvent] {
    if let text = content?.stringValue { return text.isEmpty ? [] : [.text(text)] }
    return (content?.arrayValue ?? []).compactMap { block in
      switch block["type"]?.stringValue {
      case "text":
        guard let text = block["text"]?.stringValue, !text.isEmpty else { return nil }
        return .text(text)
      case "tool_use":
        guard let id = block["id"]?.stringValue, let name = block["name"]?.stringValue else { return nil }
        return .toolUse(id: id, name: name, input: block["input"] ?? .object([:]))
      case "tool_result":
        guard let id = block["tool_use_id"]?.stringValue else { return nil }
        return .toolResult(toolUseID: id, content: resultText(block["content"]), isError: block["is_error"]?.boolValue == true)
      default:
        return nil
      }
    }
  }

  /// A tool result is a string or a list of content blocks; only their text matters here.
  private static func resultText(_ content: JSONValue?) -> String {
    if let text = content?.stringValue { return text }
    return (content?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
  }
}
