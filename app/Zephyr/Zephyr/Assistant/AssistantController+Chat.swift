// Assistant/AssistantController+Chat.swift
// Zephyr
//
// The chat side of the assistant: which turn runner a chat gets (the CLI, or the mock's script), follow-ups, the
// model, and the docked panel's open state and width.

#if os(macOS)
import Foundation
import ZephyrKit

extension AssistantController {
    /// The runner for the next turn and the account it runs as; the mock replays its script through the real tools.
    func streamer() async throws -> (any ClaudeTurnStreaming, ClaudeAccount) {
        guard isMock else {
            let (runner, account) = try await runner(systemPrompt: systemPrompt, model: model)
            return (runner, account)
        }
        guard let account = activeAccount else { throw AssistantError.noAccount }
        return (scripted(), account)
    }

    var systemPrompt: String {
        AssistantPrompt.system(riderName: app?.training.profile.name ?? "", today: app?.training.now() ?? .now)
    }

    /// Up to three replies the rider might send next; none when anything goes wrong.
    func suggestFollowUps(to answer: String) async -> [String] {
        guard let prompt = AssistantFollowUps.prompt(for: answer) else { return [] }
        let streamer: (any ClaudeTurnStreaming)? = isMock ? scripted() : try? oneShotRunner(model: "haiku")
        guard let streamer, let answer = try? await streamer.structured(prompt: prompt, schema: AssistantFollowUps.schema)
        else { return [] }
        return AssistantFollowUps.suggestions(from: answer)
    }

    func setModel(_ model: String) {
        self.model = model
        app?.show("Using \(model.capitalized) from now on")
    }

    // MARK: Panel

    func togglePanel() { setPanelOpen(!isPanelOpen) }

    func setPanelOpen(_ open: Bool) {
        isPanelOpen = open
        if open { tabs.active.requestComposerFocus() }
    }

    /// Ask Claude from a screen: opens the panel on a chat with the item mentioned, ready for the question.
    func ask(about mention: AssistantMention, question: String? = nil) {
        let chat = tabs.active.isRunning ? tabs.newTab() : tabs.active
        isPanelOpen = true
        chat.mention(mention, asking: question)
    }
}
#endif
