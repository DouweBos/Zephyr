import Foundation

/// How one print-mode turn of the bundled CLI runs as one of Zephyr's Claude accounts: Zephyr's MCP tools, a coach's
/// share of Claude's own, and never a shell or file editing.
nonisolated public struct ClaudeRunConfiguration: Sendable {
  public var cliURL: URL
  public var account: ClaudeAccount
  public var root: URL
  /// Zephyr's MCP config file; nil runs without tools (structured one-shots such as follow-up suggestions).
  public var mcpConfigFile: URL?
  /// An alias (`sonnet`, `opus`, `haiku`) or a full model name; nil lets the CLI pick.
  public var model: String?
  public var appendedSystemPrompt: String?
  public var baseEnvironment: [String: String]

  /// The MCP server's name, so its tools reach Claude as `mcp__zephyr__<tool>`.
  public static let serverName = "zephyr"

  /// Claude's own tools a run with Zephyr's also gets, as Atrium allows them: reading files, the web for research, and
  /// a to-do list for planning. No shell and no file editing: the plan changes only through Zephyr's planner.
  public static let builtInTools = ["Read", "Glob", "Grep", "WebSearch", "WebFetch", "TodoWrite"]

  public init(
    cliURL: URL, account: ClaudeAccount, root: URL, mcpConfigFile: URL? = nil, model: String? = nil,
    appendedSystemPrompt: String? = nil, baseEnvironment: [String: String] = ProcessInfo.processInfo.environment
  ) {
    self.cliURL = cliURL
    self.account = account
    self.root = root
    self.mcpConfigFile = mcpConfigFile
    self.model = model
    self.appendedSystemPrompt = appendedSystemPrompt
    self.baseEnvironment = baseEnvironment
  }

  public var environment: [String: String] { ClaudeEnvironment(root: root).variables(for: account, base: baseEnvironment) }

  public var workingDirectory: URL { ClaudeAccountStore(root: root).scratchDirectory(for: account) }

  /// Print-mode flags shared by every run: no MCP servers but Zephyr's and no prompts to answer. Tool runs may use
  /// `builtInTools` without asking; structured one-shots get no tools at all.
  public func arguments(resume sessionID: String? = nil, outputFormat: String = "stream-json", jsonSchema: String? = nil) -> [String] {
    var args = ["-p", "--output-format", outputFormat]
    if outputFormat == "stream-json" { args.append("--verbose") }
    let tools = mcpConfigFile == nil ? "" : Self.builtInTools.joined(separator: ",")
    args += ["--tools", tools, "--strict-mcp-config", "--permission-prompts", "none", "--disable-slash-commands"]
    if let mcpConfigFile {
      args += [
        "--mcp-config", mcpConfigFile.path,
        "--allowedTools", (["mcp__\(Self.serverName)"] + Self.builtInTools).joined(separator: ","),
      ]
    }
    if let model, !model.isEmpty { args += ["--model", model] }
    if let appendedSystemPrompt, !appendedSystemPrompt.isEmpty { args += ["--append-system-prompt", appendedSystemPrompt] }
    if let sessionID { args += ["--resume", sessionID] }
    if let jsonSchema { args += ["--json-schema", jsonSchema, "--no-session-persistence"] }
    return args
  }
}

/// Runs a turn and streams its events: the bundled CLI on the Mac, a scripted replay in the mock and in tests.
public protocol ClaudeTurnStreaming: Sendable {
  func stream(prompt: String, resume sessionID: String?) -> AsyncThrowingStream<ClaudeStreamEvent, Error>
  /// A one-shot answer in `schema`'s shape, without tools or a saved session.
  func structured(prompt: String, schema: JSONValue) async throws -> JSONValue
}

/// A run that failed, with what it says about the account.
nonisolated public struct ClaudeRunError: LocalizedError, Hashable, Sendable {
  public var message: String
  public var outcome: ClaudeAuthOutcome

  public init(message: String, outcome: ClaudeAuthOutcome) {
    self.message = message
    self.outcome = outcome
  }

  public var errorDescription: String? {
    switch outcome {
    case .reauth: "Your Claude account needs to sign in again."
    case .rateLimited: "Your Claude plan's usage limit is reached. Try again later or switch accounts."
    default: message
    }
  }
}
