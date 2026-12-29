// Assistant/AssistantViewModel.swift
// Zephyr
//
// One conversation with Claude, as Atrium's: each send is a print-mode turn resuming the previous session id, and each
// step is saved through `onSave` so the chat can be reopened from history.

#if os(macOS)
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class AssistantViewModel: Identifiable {
    let id: UUID
    private(set) var created: Date
    /// Saves the chat after each step; nil for previews, which never reach history.
    @ObservationIgnored var onSave: ((AssistantViewModel) -> Void)?
    /// The account the session was started under, since only it can resume the session.
    @ObservationIgnored private var sessionAccountID: UUID?
    /// What's typed in this tab's composer, kept while another tab is in front.
    var draft = ""
    /// Sessions, workouts, rides and routes picked with `@`, linked when sent if their token is still in the draft.
    private(set) var draftMentions: [AssistantMention] = []
    /// Replies the rider might send next, read off Claude's last answer.
    private(set) var followUps: [String] = []
    private(set) var items: [TranscriptItem] = []
    private(set) var isRunning = false
    /// Bumped to put the caret in this chat's composer (a new chat, Ask Claude).
    private(set) var composerFocusRequest = 0
    /// Messages sent while a turn runs, sent in order once it ends.
    private(set) var queued: [String] = []
    private(set) var issue: AssistantIssue?
    private(set) var sessionID: String?
    private(set) var totalCost: Double = 0

    /// Weak: a turn still streaming may outlive its rider's session (a rider switch, a test ending).
    @ObservationIgnored private weak var claude: AssistantController?
    @ObservationIgnored private var task: Task<Void, Never>?

    init(claude: AssistantController?, record: AssistantChatRecord? = nil) {
        self.claude = claude
        id = record?.id ?? UUID()
        created = record?.created ?? .now
        guard let record else { return }
        items = record.items.map { item in
            guard case .tool(var call) = item.kind, call.status == .running else { return item }
            call.status = .failed
            return TranscriptItem(.tool(call), id: item.id)
        }
        totalCost = record.totalCost
        // Another account's session can't be resumed; the chat then carries on in a new one.
        if record.accountID == nil || record.accountID == claude?.activeAccount?.id {
            sessionID = record.sessionID
            sessionAccountID = record.accountID
        }
    }

    var record: AssistantChatRecord {
        AssistantChatRecord(id: id, title: title, created: created, updated: .now, sessionID: sessionID,
                            accountID: sessionAccountID, totalCost: totalCost, items: items)
    }

    var isEmpty: Bool { items.isEmpty }

    /// The tab's name: the first question, as a chat app names a conversation.
    var title: String {
        for item in items {
            if case .user(let text) = item.kind {
                let text = AssistantMentions.plain(text)
                let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
                return line.count > 40 ? String(line.prefix(39)) + "…" : line
            }
        }
        return "New Chat"
    }

    private func persist() {
        guard !items.isEmpty else { return }
        onSave?(self)
    }

    // MARK: Sending

    /// `expanded` is what Claude gets instead of the text shown, for a slash command; a send during a turn waits for it.
    func send(_ text: String, expanded: String? = nil) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard !isRunning else { return queued.append(text) }
        start(text, outgoing: expanded ?? text)
    }

    /// Sends what's in the composer and clears it, acting on a slash command first.
    func sendDraft() {
        let text = AssistantMentions.resolve(draft.trimmingCharacters(in: .whitespacesAndNewlines), mentions: draftMentions)
        var expanded: String?
        switch AssistantSlashCommands.outcome(of: text) {
        case .prompt(let prompt): expanded = prompt
        case .newChat:
            clearDraft()
            return claude?.tabs.startFresh() ?? ()
        case .setModel(let model):
            clearDraft()
            return claude?.setModel(model) ?? ()
        case .invalid(let message):
            return claude?.app?.show(message) ?? ()
        case nil: break
        }
        send(text, expanded: expanded)
        clearDraft()
    }

    func removeQueued(at index: Int) {
        guard queued.indices.contains(index) else { return }
        queued.remove(at: index)
    }

    func requestComposerFocus() { composerFocusRequest += 1 }

    private func clearDraft() {
        draft = ""
        draftMentions = []
    }

    private func start(_ text: String, outgoing: String) {
        issue = nil
        followUps = []
        items.append(TranscriptItem(.user(text)))
        claude?.changes.noteUserMessage()
        persist()
        isRunning = true
        task = Task {
            await run(outgoing)
            // Stopping keeps the queue for the rider to send or drop; a finished turn takes the next one.
            if !Task.isCancelled, !isRunning, !queued.isEmpty {
                let next = queued.removeFirst()
                start(next, outgoing: next)
            }
        }
    }

    func stop() {
        guard task != nil else { return }
        task?.cancel()
        task = nil
        finishRunningTools(as: .failed)
        isRunning = false
        persist()
    }

    func dismissIssue() { issue = nil }

    // MARK: Mentions and follow-ups

    /// Puts a picked mention's token in place of the `@query` it was picked from; returns the caret after it.
    @discardableResult
    func insertMention(_ mention: AssistantMention, replacing range: NSRange) -> Int {
        let inserted = AssistantMentions.insert(mention, replacing: range, in: draft)
        draft = inserted.text
        if !draftMentions.contains(mention) { draftMentions.append(mention) }
        return inserted.caret
    }

    /// Ask Claude from a screen: the item goes in the composer as a mention, ready for the question.
    func mention(_ mention: AssistantMention, asking question: String? = nil) {
        let token = mention.token
        if !draft.contains(token) {
            let separator = draft.isEmpty || draft.last?.isWhitespace == true ? "" : " "
            draft += separator + token + " "
        }
        if !draftMentions.contains(mention) { draftMentions.append(mention) }
        if let question { draft += question }
        requestComposerFocus()
    }

    /// Tab, or a picked chip: fills the composer, never sends.
    @discardableResult
    func acceptFollowUp(_ suggestion: String? = nil) -> Bool {
        guard let text = suggestion ?? (draft.isEmpty ? followUps.first : nil) else { return false }
        draft = text
        return true
    }

    /// Asks a small model for replies to the turn that just ended; dropped if the chat has moved on by then.
    private func suggestFollowUps() async {
        guard let last = items.last(where: { if case .assistant = $0.kind { true } else { false } }),
              case .assistant(let answer) = last.kind else { return }
        guard let suggestions = await claude?.suggestFollowUps(to: answer) else { return }
        guard !isRunning, items.last(where: { if case .assistant = $0.kind { true } else { false } })?.id == last.id else { return }
        followUps = suggestions
    }

    // MARK: Running a turn

    private func run(_ prompt: String) async {
        defer { isRunning = false }
        let streamer: any ClaudeTurnStreaming
        let account: ClaudeAccount
        do {
            guard let claude else { return }
            (streamer, account) = try await claude.streamer()
            if sessionAccountID != account.id {
                sessionID = nil
                sessionAccountID = account.id
            }
        } catch AssistantError.noAccount {
            issue = .noAccount
            return
        } catch AssistantError.cliMissing {
            issue = .missingCLI(AssistantError.cliMissing.localizedDescription)
            return
        } catch {
            issue = .failed(error.localizedDescription)
            return
        }
        do {
            for try await event in streamer.stream(prompt: prompt, resume: sessionID) {
                if Task.isCancelled { break }
                apply(event, account: account)
            }
        } catch {
            if !Task.isCancelled { issue = .failed(error.localizedDescription) }
        }
        finishRunningTools(as: Task.isCancelled ? .failed : .done)
        persist()
        // Its own task, so the composer is free while the suggestions come.
        if !Task.isCancelled, issue == nil { Task { await suggestFollowUps() } }
    }

    func apply(_ event: ClaudeStreamEvent, account: ClaudeAccount?) {
        switch event {
        case .started(let session, _):
            sessionID = session
        case .text(let text):
            items.append(TranscriptItem(.assistant(text)))
        case .toolUse(let id, let name, let input):
            items.append(TranscriptItem(.tool(ToolCallItem(id: id, name: name, input: input, status: .running))))
        case .toolResult(let toolID, let content, let isError):
            updateTool(toolID) {
                $0.result = content
                $0.status = isError ? .failed : .done
            }
        case .accountIssue(let outcome):
            if let account { report(outcome, account: account) }
        case .completed(let summary):
            complete(summary, account: account)
        }
    }

    private func complete(_ summary: ClaudeRunSummary, account: ClaudeAccount?) {
        if let session = summary.sessionID { sessionID = session }
        totalCost += summary.costUSD ?? 0
        if summary.isError {
            if let account { report(summary.outcome, account: account) }
            if issue == nil { issue = .failed(summary.result ?? "Claude couldn't finish.") }
        } else if let account {
            claude?.record(.ok, for: account)
        }
        items.append(TranscriptItem(.footer(cost: summary.costUSD, seconds: summary.durationMS.map { Double($0) / 1000 })))
    }

    private func report(_ outcome: ClaudeAuthOutcome, account: ClaudeAccount) {
        claude?.record(outcome, for: account)
        switch outcome {
        case .reauth: issue = .reauth(account)
        case .rateLimited: issue = .rateLimited
        default: break
        }
    }

    private func updateTool(_ id: String, _ change: (inout ToolCallItem) -> Void) {
        guard let index = items.lastIndex(where: {
            if case .tool(let call) = $0.kind { return call.id == id }
            return false
        }), case .tool(var call) = items[index].kind else { return }
        change(&call)
        items[index].kind = .tool(call)
    }

    private func finishRunningTools(as status: ToolCallItem.Status) {
        for index in items.indices {
            if case .tool(var call) = items[index].kind, call.status == .running {
                call.status = status
                items[index].kind = .tool(call)
            }
        }
    }

    /// A finished exchange without running anything, for previews and snapshots.
    func loadFixture(prompt: String, lines: [String], followUps: [String] = []) {
        items = [TranscriptItem(.user(prompt))]
        for line in lines {
            for event in ClaudeStreamParser.events(fromLine: line) { apply(event, account: nil) }
        }
        self.followUps = followUps
    }
}
#endif
