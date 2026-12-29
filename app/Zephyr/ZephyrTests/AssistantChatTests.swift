import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The docked assistant in the mock: turns replay a script through Zephyr's real tools, plan changes go through
/// `AppSession.handle(_:)` and undo, chats save and reopen, and links, mentions and Ask Claude open the right things.
@MainActor
struct AssistantChatTests {
    private func mock(claudeAccount: Bool = true) -> AppSession {
        let app = AppSession.mock(claudeAccount: claudeAccount)
        app.assistant.scriptPause = .zero
        return app
    }

    private func finish(_ chat: AssistantViewModel) async {
        for _ in 0..<200 where chat.isRunning { try? await Task.sleep(for: .milliseconds(10)) }
        for _ in 0..<50 where chat.followUps.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aQuestionRunsTheScriptThroughTheRealToolsAndLinksTodaysSession() async throws {
        let app = mock()
        let chat = app.assistant.tabs.active
        chat.draft = "What should I do today?"
        chat.sendDraft()
        #expect(chat.draft.isEmpty && chat.isRunning)
        await finish(chat)
        let call = try #require(chat.items.lazy.compactMap { if case .tool(let call) = $0.kind { call } else { nil } }.first)
        #expect(call.tool == "get_today" && call.status == .done)
        #expect(try JSONValue.parse(try #require(call.result))["date"] != nil)
        let answer = try #require(chat.items.lazy.compactMap { if case .assistant(let text) = $0.kind { text } else { nil } }.first)
        let today = try #require(app.training.todaysSessions.first { $0.kind.isRide } ?? app.training.currentWeek?.sessions.first { $0.kind.isRide })
        #expect(ZephyrLink.extract(from: answer).contains(.session(id: today.id)))
        #expect(chat.title == "What should I do today?")
        #expect(chat.followUps == MockAssistantScript.followUps)
        #expect(chat.sessionID == "scripted-session")
    }

    @Test func aPlanChangeGoesThroughThePlannerAndUndoPutsItBack() async throws {
        let app = mock()
        let before = app.training.plan.weeks
        let chat = app.assistant.tabs.active
        chat.send("Swap today's ride for another one")
        await finish(chat)
        let call = try #require(chat.items.lazy.compactMap { if case .tool(let call) = $0.kind { call } else { nil } }.first)
        #expect(call.tool == "swap_workout")
        let id = try #require(call.changeID)
        #expect(app.training.plan.weeks != before)
        try await app.assistant.changes.undo(id: id)
        #expect(app.training.plan.weeks == before)
        #expect(app.assistant.changes.change(id: id)?.isUndone == true)
    }

    @Test func withoutAnAccountTheChatAsksForOneAndNeverRuns() async {
        let app = mock(claudeAccount: false)
        let chat = app.assistant.tabs.active
        chat.send("Hello")
        await finish(chat)
        #expect(chat.issue == .noAccount)
        #expect(!chat.items.contains { if case .assistant = $0.kind { true } else { false } })
    }

    @Test func chatsSaveAndReopenResumingOnlyUnderTheSameAccount() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ZephyrChatHistory-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AssistantHistoryStore(folder: root)
        let account = ClaudeAccount(email: "a@example.com")
        let record = AssistantChatRecord(id: UUID(), title: "Why?", created: .now, updated: .now, sessionID: "s-1", accountID: account.id,
                                         totalCost: 0.02, items: [TranscriptItem(.user("Why?")), TranscriptItem(.assistant("Because."))])
        store.save(record)
        store.flush()
        let reread = AssistantHistoryStore(folder: root)
        #expect(reread.summaries.map(\.id) == [record.id])
        #expect(reread.summaries.first?.matches("because") == true)

        let app = mock()
        let tabs = AssistantTabs(claude: app.assistant, store: reread)
        tabs.open(record.id)
        // The mock's fixture account isn't the one the session ran under, so the chat carries on in a new session.
        #expect(tabs.active.id == record.id && tabs.active.items.count == 2 && tabs.active.sessionID == nil)
        tabs.delete(record.id)
        reread.flush()
        #expect(AssistantHistoryStore(folder: root).summaries.isEmpty)
    }

    @Test func aMessageSentDuringATurnWaitsForIt() async {
        let app = mock()
        let chat = app.assistant.tabs.active
        chat.send("What should I do today?")
        chat.send("Why did my plan change?")
        #expect(chat.queued == ["Why did my plan change?"])
        await finish(chat)
        for _ in 0..<200 where chat.isRunning || !chat.queued.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        let asked = chat.items.compactMap { if case .user(let text) = $0.kind { text } else { nil } }
        #expect(asked == ["What should I do today?", "Why did my plan change?"])
    }

    @Test func slashCommandsActInZephyrAndTabsComeAndGo() async {
        let app = mock()
        let tabs = app.assistant.tabs
        tabs.active.send("Hi")
        await finish(tabs.active)
        let first = tabs.activeID
        tabs.active.draft = "/clear"
        tabs.active.sendDraft()
        #expect(tabs.activeID != first && tabs.active.isEmpty && tabs.history.map(\.id).contains(first))
        tabs.active.draft = "/model opus"
        tabs.active.sendDraft()
        #expect(app.assistant.model == "opus")
        #expect(tabs.newTab() === tabs.active && tabs.conversations.count == 1)
    }

    @Test func thePanelSitsBesideAScreen() throws {
        let app = AssistantPreview.session()
        let split = DockedPanelSplit(showsPanel: true, width: .constant(400)) { TodayView() } panel: { AssistantPanel() }
            .environment(app)
        try AssistantSnapshot.render(split, name: "panel-beside-today", size: CGSize(width: 1280, height: 820))
    }

    @Test func theToolbarToggleShowsAndHidesThePanel() async {
        let app = mock()
        #expect(!app.assistant.isPanelOpen)
        await app.handle(.toggleAssistant)
        #expect(app.assistant.isPanelOpen)
        await app.handle(.toggleAssistant)
        #expect(!app.assistant.isPanelOpen)
    }
}
