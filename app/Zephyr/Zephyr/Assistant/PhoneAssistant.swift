// Assistant/PhoneAssistant.swift
// Zephyr
//
// The iPhone's assistant through the Mac: what it shows of the Mac's chats, its composer, and the requests it sends
// over the companion's link. Every turn runs on the Mac as the rider's own Claude account.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class PhoneAssistant {
    private(set) var transcript = AssistantRemoteTranscript()
    /// Whether a Mac is on the link and has said hello.
    private(set) var hasMac = false
    /// The link went while a turn ran: the turn finishes on the Mac and is in Chat History next time.
    private(set) var lostMidTurn = false
    private(set) var macName: String?
    var isShown = false
    var draft = ""
    private(set) var mentions: [AssistantMention] = []
    @ObservationIgnored var send: (AssistantRemoteRequest) -> Void = { _ in }

    var canSend: Bool {
        transcript.canAsk && !transcript.isRunning && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func receive(_ event: AssistantRemoteEvent) {
        transcript.apply(event)
    }

    /// A Mac said hello: ask for its state and chats, and pick the open chat up again.
    func macFound(named name: String?) {
        hasMac = true
        lostMidTurn = false
        macName = name
        send(.history)
        if let id = transcript.chatID { send(.open(chatID: id)) }
    }

    func macLost() {
        guard hasMac else { return }
        hasMac = false
        lostMidTurn = transcript.isRunning
        transcript.lostMac()
    }

    func sendDraft() {
        guard canSend else { return }
        let text = AssistantMentions.resolve(draft.trimmingCharacters(in: .whitespacesAndNewlines), mentions: mentions)
        send(.ask(chatID: transcript.chatID, text: text, mentions: mentions.compactMap(\.zephyrLink)))
        draft = ""
        mentions = []
    }

    /// From Ask Claude on a session or Progress: a new chat with the item mentioned and the question ready to send.
    func ask(about mention: AssistantMention, question: String? = nil) {
        newChat()
        mentions = [mention]
        draft = mention.token + " " + (question ?? "")
        isShown = true
    }

    /// The `@query` at the end of the draft, for the mention picker.
    var mentionQuery: String? {
        AssistantMentions.query(in: draft, caret: (draft as NSString).length, excluding: mentions.map(\.token))?.query
    }

    func pick(_ mention: AssistantMention) {
        guard let found = AssistantMentions.query(in: draft, caret: (draft as NSString).length, excluding: mentions.map(\.token))
        else { return }
        draft = AssistantMentions.insert(mention, replacing: found.range, in: draft).text
        mentions.append(mention)
    }

    func acceptFollowUp(_ suggestion: String) {
        draft = suggestion
        sendDraft()
    }

    func stop() {
        guard let id = transcript.chatID else { return }
        send(.stop(chatID: id))
    }

    func undo(_ itemID: UUID) {
        guard let id = transcript.chatID else { return }
        send(.undo(chatID: id, itemID: itemID))
    }

    func newChat() {
        transcript.startFresh()
        lostMidTurn = false
    }

    func open(_ chat: AssistantRemoteChat) {
        lostMidTurn = false
        send(.open(chatID: chat.id))
    }

    func refreshHistory() {
        send(.history)
    }

    /// Previews and tests: a transcript as the Mac would have sent it.
    func load(_ events: [AssistantRemoteEvent], macName: String? = "Douwe's MacBook") {
        hasMac = true
        self.macName = macName
        events.forEach(receive)
    }
}
