// Assistant/AssistantTabs.swift
// Zephyr
//
// Assistant conversations as tabs, as Atrium keeps them: each tab is its own Claude session and keeps running while
// another is in front; closed ones stay in history.

#if os(macOS)
import Foundation
import Observation

@MainActor
@Observable
final class AssistantTabs {
    private(set) var conversations: [AssistantViewModel]
    private(set) var activeID: UUID
    /// Every saved chat, newest first.
    private(set) var history: [AssistantChatSummary]

    // Weak: a running turn can outlive the rider's session, which owns the controller.
    @ObservationIgnored private weak var claude: AssistantController?
    @ObservationIgnored let store: AssistantHistoryStore

    init(claude: AssistantController, store: AssistantHistoryStore) {
        self.claude = claude
        self.store = store
        history = store.summaries
        let first = AssistantViewModel(claude: claude)
        conversations = [first]
        activeID = first.id
        track(first)
    }

    var active: AssistantViewModel {
        conversations.first { $0.id == activeID } ?? conversations[0]
    }

    /// A fresh conversation in front; an empty front tab is reused rather than stacking blank ones.
    @discardableResult
    func newTab() -> AssistantViewModel {
        if active.isEmpty && !active.isRunning { return active }
        return insert(AssistantViewModel(claude: claude))
    }

    /// Replaces the front chat with an empty one; the old one stays in history.
    func startFresh() {
        active.stop()
        let fresh = AssistantViewModel(claude: claude)
        track(fresh)
        if let index = conversations.firstIndex(where: { $0.id == activeID }) { conversations[index] = fresh }
        activeID = fresh.id
        fresh.requestComposerFocus()
    }

    func select(_ id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        activeID = id
    }

    /// Stops and drops a conversation, which stays in history; the last tab becomes an empty chat.
    func close(_ id: UUID) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].stop()
        guard conversations.count > 1 else { return startFresh() }
        conversations.remove(at: index)
        if activeID == id { activeID = conversations[min(index, conversations.count - 1)].id }
    }

    func isOpen(_ id: UUID) -> Bool { conversations.contains { $0.id == id } }

    /// Brings a saved chat to the front: in its tab when it's open, else in the empty front tab or a new one.
    func open(_ id: UUID) {
        if isOpen(id) { return select(id) }
        guard let record = store.load(id) else {
            history.removeAll { $0.id == id }
            return
        }
        let conversation = AssistantViewModel(claude: claude, record: record)
        track(conversation)
        if active.isEmpty && !active.isRunning, let index = conversations.firstIndex(where: { $0.id == activeID }) {
            conversations[index] = conversation
            activeID = conversation.id
        } else {
            insert(conversation)
        }
    }

    /// Deletes a saved chat; when it's open, its tab closes too.
    func delete(_ id: UUID) {
        if isOpen(id) {
            conversations.first { $0.id == id }?.onSave = nil
            close(id)
        }
        store.delete(id)
        history.removeAll { $0.id == id }
    }

    @discardableResult
    private func insert(_ conversation: AssistantViewModel) -> AssistantViewModel {
        track(conversation)
        let index = conversations.firstIndex { $0.id == activeID }.map { $0 + 1 } ?? conversations.endIndex
        conversations.insert(conversation, at: index)
        activeID = conversation.id
        return conversation
    }

    private func track(_ conversation: AssistantViewModel) {
        conversation.onSave = { [weak self] chat in self?.save(chat) }
    }

    private func save(_ chat: AssistantViewModel) {
        let record = chat.record
        store.save(record)
        history.removeAll { $0.id == record.id }
        history.insert(AssistantChatSummary(record), at: 0)
    }
}
#endif
