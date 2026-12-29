import Foundation
import Testing
@testable import ZephyrKit

/// The chat's own pieces: mentions sent as links, slash commands, follow-ups, the system prompt and the scripted Claude
/// the mock and tests run instead of the CLI.
@MainActor
struct AssistantChatKitTests {
  final class EchoTools: MCPToolProvider {
    let tools = [MCPTool(name: "echo", title: "Echo", description: "Echoes.", inputSchema: ["type": "object"])]
    func call(tool name: String, arguments: JSONValue) async -> MCPToolResult { .json(arguments) }
  }

  @Test func mentionsAreSentAsZephyrLinksAndShownByName() throws {
    let mention = AssistantMention(link: .workout(id: "ss-3x12"), title: "Sweet spot [3×12]")
    let typed = "Can I do @Swe"
    let query = try #require(AssistantMentions.query(in: typed, caret: (typed as NSString).length))
    #expect(query.query == "Swe")
    let inserted = AssistantMentions.insert(mention, replacing: query.range, in: typed)
    #expect(inserted.text == "Can I do @Sweet spot (3×12) ")
    let sent = AssistantMentions.resolve(inserted.text + "on Friday?", mentions: [mention])
    #expect(sent == "Can I do [@Sweet spot (3×12)](zephyr://workout/ss-3x12) on Friday?")
    #expect(AssistantMentions.plain(sent) == "Can I do @Sweet spot (3×12) on Friday?")
    #expect(AssistantMentions.query(in: "mail@me", caret: 7) == nil)
  }

  @Test func slashCommandsExpandOrActLocallyAndFollowUpsAreCleaned() {
    #expect(AssistantSlashCommands.suggestions(for: "/w").map(\.name) == ["why", "week"])
    #expect(AssistantSlashCommands.outcome(of: "/why") == .prompt("Why did my plan change this week?"))
    #expect(AssistantSlashCommands.outcome(of: "/find vo2 on thursday")
      == .prompt("Find a workout: vo2 on thursday. Show me the options before scheduling anything."))
    #expect(AssistantSlashCommands.outcome(of: "/model opus") == .setModel("opus"))
    #expect(AssistantSlashCommands.outcome(of: "/model gpt") == .invalid("Pick a model: sonnet, opus, haiku."))
    #expect(AssistantSlashCommands.outcome(of: "/usr/bin") == nil)
    let answer: JSONValue = ["suggestions": ["Yes, move it", "yes,  move it", "Show me", "A", "B"]]
    #expect(AssistantFollowUps.suggestions(from: answer) == ["Yes, move it", "Show me", "A"])
    #expect(AssistantPrompt.system(riderName: "Ada", today: .now).contains("never invent others"))
  }

  @Test func theScriptedClaudeAnswersItsToolCallsWithTheRealTools() async throws {
    let tools = EchoTools()
    let claude = ScriptedClaude(tools: tools, suggestions: ["Next"]) { prompt, turn in
      [ScriptedClaude.Line.start(), ScriptedClaude.Line.tool("t1", "echo", ["turn": .number(Double(turn))]),
       ScriptedClaude.Line.text("You said \(prompt)"), ScriptedClaude.Line.done()]
    }
    var events: [ClaudeStreamEvent] = []
    for try await event in claude.stream(prompt: "hi", resume: nil) { events.append(event) }
    #expect(events.contains(.toolResult(toolUseID: "t1", content: #"{"turn":0}"#, isError: false)))
    #expect(events.contains(.text("You said hi")))
    #expect(AssistantFollowUps.suggestions(from: try await claude.structured(prompt: "", schema: [:])) == ["Next"])
  }
}
