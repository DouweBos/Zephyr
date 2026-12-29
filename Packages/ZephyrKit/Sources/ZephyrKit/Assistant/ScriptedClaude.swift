import Foundation

/// A stand-in for the CLI in the mock and in tests: replays scripted stream-json lines, and answers each scripted tool
/// call to Zephyr's tools by really calling them, so the transcript, cards, tools and change log all run without a CLI
/// or network.
public final class ScriptedClaude: ClaudeTurnStreaming, @unchecked Sendable {
  /// The lines for a turn, given its prompt and how many turns came before.
  public typealias Script = @MainActor (_ prompt: String, _ turn: Int) -> [String]

  private let script: Script
  private weak var tools: (any MCPToolProvider)?
  private let suggestions: [String]
  private let pause: Duration
  private var turn = 0

  public init(tools: (any MCPToolProvider)?, suggestions: [String] = [], pause: Duration = .zero, script: @escaping Script) {
    self.script = script
    self.tools = tools
    self.suggestions = suggestions
    self.pause = pause
  }

  public func stream(prompt: String, resume sessionID: String?) -> AsyncThrowingStream<ClaudeStreamEvent, Error> {
    let number = turn
    turn += 1
    return AsyncThrowingStream { continuation in
      let task = Task { @MainActor in
        for line in self.script(prompt, number) {
          if Task.isCancelled { break }
          if self.pause > .zero { try? await Task.sleep(for: self.pause) }
          for event in ClaudeStreamParser.events(fromLine: line) {
            continuation.yield(event)
            if case .toolUse(let id, let name, let input) = event, name.hasPrefix("mcp__\(ClaudeRunConfiguration.serverName)__"),
              let tools = self.tools
            {
              let result = await tools.call(tool: String(name.dropFirst("mcp__\(ClaudeRunConfiguration.serverName)__".count)), arguments: input)
              continuation.yield(.toolResult(toolUseID: id, content: result.text, isError: result.isError))
            }
          }
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  public func structured(prompt: String, schema: JSONValue) async throws -> JSONValue {
    ["suggestions": .array(suggestions.map { .string($0) })]
  }

  /// Stream-json lines, for writing scripts.
  public enum Line {
    public static func start(_ session: String = "scripted-session") -> String {
      #"{"type":"system","subtype":"init","session_id":"\#(session)","model":"scripted"}"#
    }

    public static func text(_ text: String) -> String {
      let line: JSONValue = ["type": "assistant", "message": ["content": [["type": "text", "text": .string(text)]]]]
      return line.encoded()
    }

    public static func tool(_ id: String, _ name: String, _ input: JSONValue = [:]) -> String {
      let full = "mcp__\(ClaudeRunConfiguration.serverName)__\(name)"
      let line: JSONValue = ["type": "assistant", "message": ["content": [["type": "tool_use", "id": .string(id), "name": .string(full), "input": input]]]]
      return line.encoded()
    }

    /// A tool's answer, for fixtures that replay a finished turn without calling anything.
    public static func result(_ id: String, _ content: String, isError: Bool = false) -> String {
      let line: JSONValue = ["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": .string(id),
                                                                      "content": .string(content), "is_error": .bool(isError)]]]]
      return line.encoded()
    }

    public static func done(_ session: String = "scripted-session", cost: Double = 0.012) -> String {
      let line: JSONValue = ["type": "result", "subtype": "success", "session_id": .string(session), "result": "",
                             "total_cost_usd": .number(cost), "duration_ms": 2400]
      return line.encoded()
    }
  }
}
