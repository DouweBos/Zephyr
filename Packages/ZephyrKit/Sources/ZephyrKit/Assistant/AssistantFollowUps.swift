import Foundation

/// Replies the rider might send next, as Argus and Atrium suggest them: a small model reads Claude's last answer once a
/// turn ends. The composer shows them as chips while it's empty; Tab takes the first.
nonisolated public enum AssistantFollowUps {
  public static let maxCount = 3
  static let maxLength = 100
  static let maxInput = 6_000

  /// What the small model is asked, or nil when the answer says nothing.
  public static func prompt(for answer: String) -> String? {
    let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let snippet = trimmed.count > maxInput ? String(trimmed.suffix(maxInput)) : trimmed
    return """
      Here is the last message a cycling coach in a training app sent its rider. If it asks a question, offers options \
      or proposes next steps, write up to \(maxCount) replies the rider could send next, each a short instruction written \
      as the rider (e.g. "Yes, move it to Thursday", "Show me the workout"). If it suggests nothing, return an empty \
      list. Don't use tools.

      Coach's message:
      \(snippet)
      """
  }

  /// The `--json-schema` the answer comes back in.
  public static let schema: JSONValue = [
    "type": "object", "properties": ["suggestions": ["type": "array", "items": ["type": "string"]]], "required": ["suggestions"],
  ]

  /// The suggestions in a structured answer: trimmed, deduplicated, capped; overlong ones dropped.
  public static func suggestions(from answer: JSONValue) -> [String] {
    var seen = Set<String>()
    var out: [String] = []
    for item in answer["suggestions"]?.stringList ?? [] {
      let text = item.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      guard !text.isEmpty, text.count <= maxLength, seen.insert(text.lowercased()).inserted else { continue }
      out.append(text)
      if out.count == maxCount { break }
    }
    return out
  }
}

/// The assistant's `/` menu with Zephyr's own commands: most expand into a prompt for Claude; `/clear` and `/model`
/// act in Zephyr without reaching it.
nonisolated public struct AssistantSlashCommand: Identifiable, Hashable, Sendable {
  public enum Action: Hashable, Sendable {
    /// Sent to Claude with `{}` replaced by the argument, or `fallback` without one.
    case prompt(String, fallback: String)
    case newChat
    case setModel
  }

  public var name: String
  public var description: String
  public var argumentHint: String
  public var symbol: String
  public var action: Action

  public var id: String { name }
}

nonisolated public enum AssistantSlashCommands {
  public static let all: [AssistantSlashCommand] = [
    .init(name: "today", description: "Today's session and how ready you are", argumentHint: "", symbol: "sun.horizon",
          action: .prompt("Brief me on today, focusing on {}.", fallback: "Brief me on today: my session, readiness and what to watch.")),
    .init(name: "why", description: "Why did my plan change?", argumentHint: "[session]", symbol: "questionmark.bubble",
          action: .prompt("Why did my plan change around {}?", fallback: "Why did my plan change this week?")),
    .init(name: "week", description: "Go through this week", argumentHint: "", symbol: "calendar",
          action: .prompt("Go through this week, focusing on {}.", fallback: "Go through my week: what's done, what's left and how it fits the block.")),
    .init(name: "tired", description: "I'm tired: what should I do?", argumentHint: "[how you feel]", symbol: "bed.double",
          action: .prompt("I'm tired: {}. What should I do today? Don't change anything until I say.",
                          fallback: "I'm tired. What should I do today? Don't change anything until I say.")),
    .init(name: "find", description: "Find a workout for a day", argumentHint: "<what and when>", symbol: "magnifyingglass",
          action: .prompt("Find a workout: {}. Show me the options before scheduling anything.",
                          fallback: "Suggest a workout for my next free day. Show me the options before scheduling anything.")),
    .init(name: "ftp", description: "Where's my FTP heading?", argumentHint: "", symbol: "bolt",
          action: .prompt("Where's my FTP heading? {}", fallback: "Where's my FTP heading, and what's driving it?")),
    .init(name: "clear", description: "Start a new chat", argumentHint: "", symbol: "plus.bubble", action: .newChat),
    .init(name: "model", description: "Switch the model", argumentHint: "<sonnet|opus|haiku>", symbol: "cpu", action: .setModel),
  ]

  public static let models = ["sonnet", "opus", "haiku"]

  /// Open only while the first word is still being typed.
  public static func suggestions(for text: String) -> [AssistantSlashCommand] {
    guard text.hasPrefix("/"), !text.contains(where: \.isWhitespace) else { return [] }
    let needle = text.dropFirst().lowercased()
    return all.filter { needle.isEmpty || $0.name.hasPrefix(needle) }
  }

  public static func command(named name: String) -> AssistantSlashCommand? { all.first { $0.name == name.lowercased() } }

  public enum Outcome: Hashable, Sendable {
    case prompt(String)
    case newChat
    case setModel(String)
    /// `/model` with no or an unknown model: Claude never hears it.
    case invalid(String)
  }

  /// What sending `message` does, or nil when it isn't a known command and goes to Claude as written.
  public static func outcome(of message: String) -> Outcome? {
    let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("/") else { return nil }
    let name = trimmed.dropFirst().prefix { !$0.isWhitespace }
    guard let command = command(named: String(name)) else { return nil }
    let argument = trimmed.dropFirst(name.count + 1).trimmingCharacters(in: .whitespacesAndNewlines)
    switch command.action {
    case .prompt(let template, let fallback):
      return .prompt(argument.isEmpty ? fallback : template.replacingOccurrences(of: "{}", with: argument))
    case .newChat:
      return .newChat
    case .setModel:
      let model = argument.lowercased()
      return models.contains(model) ? .setModel(model) : .invalid("Pick a model: \(models.joined(separator: ", ")).")
    }
  }
}
