import Foundation
import Testing
@testable import ZephyrKit

/// Zephyr's own Claude logins: the environment each run gets, the accounts file, and what a run's output says about
/// its account.
struct ClaudeAccountsTests {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent("ClaudeAccountsTests-\(UUID().uuidString)", isDirectory: true)

  @Test func everyRunGetsTheAccountsOwnFoldersAndNoInheritedLogin() {
    let account = ClaudeAccount()
    let base = [
      "PATH": "/usr/bin", "HOME": "/Users/rider", "ANTHROPIC_API_KEY": "sk-leak", "ANTHROPIC_AUTH_TOKEN": "t",
      "CLAUDE_CODE_OAUTH_TOKEN": "o", "CLAUDE_CONFIG_DIR": "/Users/rider/.claude", "CLAUDE_SECURESTORAGE_CONFIG_DIR": "/x",
      "ANTHROPIC_BASE_URL": "https://proxy.example", "CLAUDE_CODE_USE_BEDROCK": "1",
    ]
    let environment = ClaudeEnvironment(root: root)
    let env = environment.variables(for: account, base: base)
    #expect(env["PATH"] == "/usr/bin" && env["HOME"] == "/Users/rider")
    for key in ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_BASE_URL", "CLAUDE_CODE_USE_BEDROCK"] {
      #expect(env[key] == nil)
    }
    let folder = root.appendingPathComponent("claude-accounts/\(account.id.uuidString.lowercased())").path
    #expect(env["CLAUDE_SECURESTORAGE_CONFIG_DIR"] == folder)
    #expect(env["CLAUDE_CONFIG_DIR"] == folder + "/config")
    #expect(!ClaudeEnvironment.sanitized(base).keys.contains { $0.hasPrefix("CLAUDE_") || $0.hasPrefix("ANTHROPIC_") })
  }

  @Test func theFirstAccountRunsTheAssistantAndRemovingItTakesItsFolder() throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ClaudeAccountStore(root: root)
    #expect(store.activeAccount() == nil)
    let first = try store.upsert(ClaudeAccount(email: "a@example.com"))
    let second = try store.upsert(ClaudeAccount(email: "b@example.com"))
    #expect(store.activeAccount()?.id == first.id)
    try store.setActive(id: second.id)
    #expect(store.activeAccount()?.id == second.id)
    try store.prepareDirectories(for: second)
    let config = store.environment.configDirectory(for: second)
    #expect(FileManager.default.fileExists(atPath: config.appendingPathComponent(".claude.json").path))
    try store.remove(id: second.id)
    #expect(store.activeAccount()?.id == first.id)
    #expect(!FileManager.default.fileExists(atPath: store.environment.credentialDirectory(for: second).path))
  }

  @Test func signingInTwiceAsTheSamePersonKeepsOneAccountWithTheCLIsIdentity() throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ClaudeAccountStore(root: root)
    let old = try store.upsert(ClaudeAccount(email: "a@example.com"))
    var fresh = ClaudeAccount()
    try store.prepareDirectories(for: fresh)
    let identity = #"{"oauthAccount": {"emailAddress": "a@example.com", "organizationName": "Club", "organizationType": "claude_max"}}"#
    try Data(identity.utf8).write(to: store.environment.configDirectory(for: fresh).appendingPathComponent(".claude.json"))
    let read = store.identity(for: fresh)
    #expect(read == ClaudeIdentity(email: "a@example.com", organizationName: "Club", subscriptionType: "max"))
    fresh.email = read.email
    try store.upsert(fresh)
    try store.dedupe(keeping: fresh.id)
    #expect(store.accounts().map(\.id) == [fresh.id])
    #expect(store.account(id: old.id) == nil)
    #expect(store.refreshIdentities().first?.planDescription == "Club · Max")
  }

  @Test func aRunsOwnErrorsFlagTheAccountAndASuccessClearsThem() throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ClaudeAccountStore(root: root)
    let account = try store.upsert(ClaudeAccount(email: "a@example.com"))
    #expect(ClaudeAuthOutcome.classify(failureText: "OAuth token expired. Please run /login") == .reauth)
    #expect(ClaudeAuthOutcome.classify(failureText: "You've hit your weekly limit · Please run /login") == .rateLimited)
    #expect(ClaudeAuthOutcome.classify(failureText: "listening on port 4290") == .unknown)
    #expect(ClaudeAuthOutcome.classify(streamLine: #"{"type":"assistant","error":"authentication_failed","message":{}}"#) == .reauth)
    #expect(try store.record(.reauth, for: account.id))
    #expect(store.account(id: account.id)?.needsReauth == true)
    #expect(try !store.record(.unknown, for: account.id))
    #expect(try store.record(.ok, for: account.id))
    #expect(store.account(id: account.id)?.needsReauth == false)
  }

  @Test func theCLIsStreamBecomesTranscriptEvents() {
    let lines = [
      #"{"type":"system","subtype":"init","session_id":"s1","model":"claude-sonnet"}"#,
      #"{"type":"assistant","message":{"content":[{"type":"text","text":"Looking."},{"type":"tool_use","id":"t1","name":"mcp__zephyr__get_plan","input":{"weeks":1}}]}}"#,
      #"{"type":"assistant","parent_tool_use_id":"t0","message":{"content":[{"type":"text","text":"subagent"}]}}"#,
      #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":[{"type":"text","text":"{}"}]}]}}"#,
      #"{"type":"result","subtype":"success","session_id":"s1","result":"Done","total_cost_usd":0.01,"duration_ms":1200}"#,
      "not json",
    ]
    let events = lines.flatMap(ClaudeStreamParser.events(fromLine:))
    #expect(events == [
      .started(sessionID: "s1", model: "claude-sonnet"),
      .text("Looking."),
      .toolUse(id: "t1", name: "mcp__zephyr__get_plan", input: ["weeks": 1]),
      .toolResult(toolUseID: "t1", content: "{}", isError: false),
      .completed(ClaudeRunSummary(sessionID: "s1", result: "Done", costUSD: 0.01, durationMS: 1200)),
    ])
  }

  @Test func runsGetZephyrsToolsAndClaudesReadingAndWebToolsButNoShellOrEditing() {
    let config = ClaudeRunConfiguration(
      cliURL: URL(fileURLWithPath: "/claude"), account: ClaudeAccount(), root: root,
      mcpConfigFile: root.appendingPathComponent("mcp.json"), model: "sonnet", appendedSystemPrompt: "Coach")
    let args = config.arguments(resume: "s1")
    let tools = args[args.firstIndex(of: "--tools")! + 1].split(separator: ",").map(String.init)
    #expect(tools == ["Read", "Glob", "Grep", "WebSearch", "WebFetch", "TodoWrite"])
    #expect(!tools.contains("Bash") && !tools.contains("Edit") && !tools.contains("Write"))
    #expect(args.contains("--strict-mcp-config") && args.contains("--disable-slash-commands"))
    #expect(args[args.firstIndex(of: "--allowedTools")! + 1].hasPrefix("mcp__zephyr,"))
    #expect(args.suffix(2) == ["--resume", "s1"])
    let oneShot = ClaudeRunConfiguration(cliURL: config.cliURL, account: config.account, root: root)
      .arguments(outputFormat: "json", jsonSchema: "{}")
    #expect(oneShot[oneShot.firstIndex(of: "--tools")! + 1] == "" && oneShot.contains("--no-session-persistence"))
  }
}
