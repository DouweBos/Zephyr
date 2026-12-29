import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The iPhone's assistant through the Mac: the Mac advertises while awake and signed in, runs the phone's turns in the
/// rider's own chats and streams them back, and the phone draws them with the same cards.
@MainActor
struct PhoneAssistantTests {
    private final class PhoneKey {}

    /// A phone and a Mac in one process: what the relay sends goes straight into the phone's assistant.
    @MainActor
    private struct Pair {
        let app: AppSession
        let relay: AssistantRemoteRelay
        let phone = PhoneAssistant()
        let key = PhoneKey()
        var id: ObjectIdentifier { ObjectIdentifier(key) }

        init() {
            app = AppSession.mock()
            app.assistant.scriptPause = .zero
            relay = app.assistant.remote
            let phone = phone
            relay.send = { event, _ in phone.receive(event) }
            phone.send = { [relay, key] request in relay.handle(request, from: ObjectIdentifier(key)) }
        }

        func finish() async {
            for _ in 0..<300 {
                relay.tick()
                let chat = phone.transcript.chatID.flatMap { id in app.assistant.tabs.conversations.first { $0.id == id } }
                if let chat, !chat.isRunning, !chat.followUps.isEmpty { break }
                try? await Task.sleep(for: .milliseconds(10))
            }
            relay.tick()
        }
    }

    @Test func theMacAdvertisesWhileAwakeAndSignedInWithOrWithoutARide() {
        let app = AppSession.mock()
        #expect(app.zephyrRide == nil && app.hostsRideRemote)
        app.macAwakeChanged(false)
        #expect(!app.hostsRideRemote)
        app.macAwakeChanged(true)
        #expect(app.hostsRideRemote)
        #expect(!AppSession.mock(signedIn: false).hostsRideRemote)
    }

    @Test func aPhonesQuestionRunsOnTheMacAndStreamsBackAsTheMacDrawsIt() async throws {
        let pair = Pair()
        pair.phone.macFound(named: "Douwe's MacBook")
        pair.relay.tick()
        #expect(pair.phone.transcript.state == .available(account: "rider@example.com", model: pair.app.assistant.model))
        pair.phone.draft = "What should I do today?"
        pair.phone.sendDraft()
        #expect(pair.phone.draft.isEmpty)
        await pair.finish()

        let transcript = pair.phone.transcript
        let chat = try #require(pair.app.assistant.tabs.conversations.first { $0.id == transcript.chatID })
        #expect(transcript.items.first?.kind == .user("What should I do today?"))
        #expect(transcript.items.contains { if case .tool(let title, .done, false) = $0.kind { title == "Looked at today" } else { false } })
        let answer = try #require(transcript.items.first { if case .assistant = $0.kind { true } else { false } })
        let today = try #require(pair.app.training.todaysSessions.first { $0.kind.isRide }
                                 ?? pair.app.training.currentWeek?.sessions.first { $0.kind.isRide })
        #expect(answer.links.contains(.session(id: today.id)))
        #expect(!transcript.isRunning && transcript.followUps == MockAssistantScript.followUps)
        // The chat is the Mac's own, in its history, with the same lines.
        #expect(transcript.items.count == AssistantRemoteRelay.items(chat.items, changes: pair.app.assistant.changes).count)

        pair.phone.refreshHistory()
        #expect(pair.phone.transcript.chats.contains { $0.id == chat.id })
        pair.phone.newChat()
        pair.phone.open(try #require(pair.phone.transcript.chats.first { $0.id == chat.id }))
        pair.relay.tick()
        #expect(pair.phone.transcript.items == transcript.items)
    }

    @Test func aPlanChangeFromThePhoneIsTheMacsPlannerCommandWithItsUndo() async throws {
        let pair = Pair()
        pair.phone.macFound(named: nil)
        let session = try #require(pair.app.training.todaysSessions.first { $0.kind.isRide }
                                   ?? pair.app.training.currentWeek?.sessions.first { $0.kind.isRide })
        let before = session.kind.templateID
        pair.phone.ask(about: pair.app.mention(for: .session(id: session.id)), question: "Swap it for another")
        #expect(pair.phone.isShown && pair.phone.draft.hasPrefix("@"))
        pair.phone.sendDraft()
        await pair.finish()
        #expect(pair.app.training.session(id: session.id)?.kind.templateID != before)

        let change = try #require(pair.phone.transcript.items.first { if case .change(_, false) = $0.kind { true } else { false } })
        pair.phone.undo(change.id)
        for _ in 0..<100 where pair.app.training.session(id: session.id)?.kind.templateID != before {
            try? await Task.sleep(for: .milliseconds(10))
        }
        pair.relay.tick()
        #expect(pair.app.training.session(id: session.id)?.kind.templateID == before)
        #expect(pair.phone.transcript.items.contains { if case .change(_, true) = $0.kind { true } else { false } })
    }

    @Test func thePhoneSaysWhyTheMacCantAnswer() {
        let phone = PhoneAssistant()
        #expect(!phone.transcript.canAsk)
        phone.load([.state(.otherRider)])
        phone.draft = "Hi"
        #expect(!phone.canSend)
        phone.load([.state(.available(account: "rider@example.com", model: "sonnet"))])
        #expect(phone.canSend)
        let chat = UUID()
        phone.load([.chat(id: chat, title: "Hi"), .turn(chatID: chat, running: true, followUps: [], issue: nil)])
        phone.macLost()
        #expect(phone.lostMidTurn && !phone.hasMac && !phone.transcript.canAsk)
    }

    @Test func thePhonesSheetRenders() throws {
        let app = AppSession.mock()
        let ready = PhoneAssistant()
        ready.load(PhoneAssistantPreview.events(app))
        let size = CGSize(width: 393, height: 852)
        try AssistantSnapshot.render(PhoneAssistantSheet(assistant: ready).environment(app), name: "phone-assistant", size: size)
        try AssistantSnapshot.render(PhoneAssistantSheet(assistant: PhoneAssistant()).environment(app), name: "phone-assistant-no-mac",
                                     size: size)
    }
}
