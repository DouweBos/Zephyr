// Assistant/AssistantRemoteRelay.swift
// Zephyr
//
// The Mac's assistant for a phone over the companion's link: runs the phone's turns in the rider's own chats and
// streams each changed transcript line back, as the panel would draw it.

#if os(macOS)
import Foundation
import ZephyrKit

@MainActor
final class AssistantRemoteRelay {
    private struct Turn: Equatable {
        var running: Bool
        var followUps: [String]
        var issue: String?
    }

    /// What each phone has open and has been sent, so only what changed crosses the link.
    private struct Phone {
        var chatID: UUID?
        var sent: [UUID: AssistantRemoteItem] = [:]
        var turn: Turn?
        var state: AssistantRemoteState?
    }

    private var phones: [ObjectIdentifier: Phone] = [:]
    private weak var claude: AssistantController?
    var send: (AssistantRemoteEvent, ObjectIdentifier) -> Void = { _, _ in }

    init(claude: AssistantController) {
        self.claude = claude
    }

    var hasPhones: Bool { !phones.isEmpty }

    func handle(_ request: AssistantRemoteRequest, from phone: ObjectIdentifier) {
        guard let claude else { return }
        if phones[phone] == nil { phones[phone] = Phone() }
        switch request {
        case .history:
            send(.chats(claude.tabs.history.map { AssistantRemoteChat(id: $0.id, title: $0.title, updatedAt: $0.updated) }), phone)
        case .open(let id):
            guard conversation(id) != nil else { return }
            subscribe(phone, to: id)
        case .ask(let id, let text, let mentions):
            ask(id, Self.message(text, mentions: mentions), from: phone)
        case .stop(let id):
            conversation(id)?.stop()
        case .undo(let chatID, let itemID):
            guard let chat = conversation(chatID), let changeID = Self.changeID(for: itemID, in: chat.items) else { break }
            Task { try? await claude.changes.undo(id: changeID) }
        }
        tick()
    }

    /// The question goes to its chat, or a new one, which the phone then follows.
    private func ask(_ id: UUID?, _ text: String, from phone: ObjectIdentifier) {
        guard let claude, claude.hasAccount else { return }
        let chat = id.flatMap(conversation) ?? claude.tabs.newTab()
        chat.send(text)
        if phones[phone]?.chatID != chat.id { subscribe(phone, to: chat.id) }
    }

    func phoneLeft(_ phone: ObjectIdentifier) {
        phones[phone] = nil
    }

    /// Sends each phone whatever changed since the last tick: the state, its chat's lines and the turn.
    func tick() {
        guard let claude else { return }
        for (phone, var entry) in phones {
            let chat = entry.chatID.flatMap { id in claude.tabs.conversations.first { $0.id == id } }
            let state = Self.state(claude, issue: chat?.issue)
            if state != entry.state {
                entry.state = state
                send(.state(state), phone)
            }
            if let chat {
                for item in Self.items(chat.items, changes: claude.changes) where entry.sent[item.id] != item {
                    entry.sent[item.id] = item
                    send(.item(chatID: chat.id, item), phone)
                }
                let turn = Turn(running: chat.isRunning, followUps: chat.followUps, issue: chat.issue.map(Self.words))
                if turn != entry.turn {
                    entry.turn = turn
                    send(.turn(chatID: chat.id, running: turn.running, followUps: turn.followUps, issue: turn.issue), phone)
                }
            }
            phones[phone] = entry
        }
    }

    private func subscribe(_ phone: ObjectIdentifier, to id: UUID) {
        guard let chat = conversation(id) else { return }
        phones[phone] = Phone(chatID: id, state: phones[phone]?.state)
        send(.chat(id: id, title: chat.title), phone)
    }

    /// The chat in its tab, opening it from history when it isn't.
    private func conversation(_ id: UUID) -> AssistantViewModel? {
        guard let tabs = claude?.tabs else { return nil }
        if !tabs.isOpen(id) { tabs.open(id) }
        return tabs.conversations.first { $0.id == id }
    }

    /// The phone's text with each mention it hasn't already linked added as a link, so the tools and cards see it.
    static func message(_ text: String, mentions: [ZephyrLink]) -> String {
        let linked = Set(ZephyrLink.extract(from: text))
        let extra = mentions.filter { !linked.contains($0) }.map { "[link](\($0.url.absoluteString))" }
        return extra.isEmpty ? text : text + "\n\n" + extra.joined(separator: " ")
    }

    static func state(_ claude: AssistantController, issue: AssistantIssue?) -> AssistantRemoteState {
        guard let account = claude.activeAccount else { return .noAccount }
        switch issue {
        case .reauth: return .needsSignIn
        case .rateLimited: return .limitReached
        default: return .available(account: account.email ?? account.displayName, model: claude.model)
        }
    }

    /// The Mac's banner wording, said as from the phone.
    static func words(_ issue: AssistantIssue) -> String {
        switch issue {
        case .noAccount: "Add a Claude account in Zephyr on your Mac."
        case .missingCLI(let message), .failed(let message): message
        case .reauth(let account): "\(account.displayName) needs to sign in again on your Mac."
        case .rateLimited: "This Claude account has reached its usage limit. Try again later or switch accounts on your Mac."
        }
    }

    /// The transcript as the phone draws it: a plan change follows its tool line as a row of its own.
    static func items(_ transcript: [TranscriptItem], changes: AssistantChangeLog) -> [AssistantRemoteItem] {
        transcript.flatMap { item -> [AssistantRemoteItem] in
            switch item.kind {
            case .user(let text):
                return [AssistantRemoteItem(id: item.id, kind: .user(AssistantMentions.plain(text)), links: ZephyrLink.extract(from: text)).fitted()]
            case .assistant(let text):
                return [AssistantRemoteItem(id: item.id, kind: .assistant(text), links: ZephyrLink.extract(from: text)).fitted()]
            case .tool(let call):
                let status: AssistantRemoteItem.ToolStatus = switch call.status {
                case .running: .running
                case .done: .done
                case .failed: .failed
                }
                var lines = [AssistantRemoteItem(id: item.id, kind: .tool(title: call.title, status: status, waitsForYes: call.awaitsConfirmation))]
                if let id = call.changeID, let change = changes.change(id: id) {
                    lines.append(AssistantRemoteItem(id: changeItemID(item.id), kind: .change(summary: change.summary, undone: change.isUndone)))
                }
                return lines
            case .footer(let cost, let seconds):
                return [AssistantRemoteItem(id: item.id, kind: .footer(seconds: seconds, cost: cost))]
            }
        }
    }

    /// A change row's id, kept apart from its tool line's.
    static func changeItemID(_ id: UUID) -> UUID {
        var bytes = id.uuid
        bytes.15 ^= 0xFF
        return UUID(uuid: bytes)
    }

    static func changeID(for itemID: UUID, in transcript: [TranscriptItem]) -> String? {
        for item in transcript where item.id == itemID || changeItemID(item.id) == itemID {
            if case .tool(let call) = item.kind { return call.changeID }
        }
        return nil
    }
}
#endif
