import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The assistant's links into Zephyr: answers' cards and links open where things live, `@` finds what to mention, and
/// Ask Claude puts the item in the composer.
@MainActor
struct AssistantLinksTests {
    private func mock() -> AppSession {
        let app = AppSession.mock()
        app.assistant.scriptPause = .zero
        return app
    }

    @Test func linksOpenWhereTheyLiveAndAskClaudeMentionsTheItem() async throws {
        let app = mock()
        let session = try #require(app.training.currentWeek?.sessions.first { !Calendar.training.isDate($0.date, inSameDayAs: app.training.now()) })
        await app.handleOpenURL(ZephyrLink.session(id: session.id).url)
        #expect(app.selectedTab == .plan && app.openSessionID == session.id)
        await app.handleOpenURL(URL(string: "zephyr://route/alpe-dhuez")!)
        #expect(app.openedLink == .route(id: "alpe-dhuez"))

        #expect(!app.assistant.isPanelOpen)
        app.askAssistant(about: .session(id: session.id), question: "Can I move this?")
        #expect(app.assistant.isPanelOpen)
        let chat = app.assistant.tabs.active
        #expect(chat.draft == "@\(SessionReview.name(of: session)) Can I move this?")
        chat.sendDraft()
        guard case .user(let sent) = try #require(chat.items.first).kind else { throw CancellationError() }
        #expect(sent == "[@\(SessionReview.name(of: session))](zephyr://session/\(session.id)) Can I move this?")
        chat.stop()
    }

    @Test func atFindsSessionsWorkoutsRidesAndRoutes() throws {
        let app = mock()
        #expect(AssistantMentionSearch.candidates(for: "", in: app).allSatisfy { if case .session = $0.zephyrLink { true } else { false } })
        let alpe = AssistantMentionSearch.candidates(for: "alpe", in: app)
        #expect(alpe.contains { $0.zephyrLink == .route(id: "alpe-dhuez") })
        let workout = try #require(WorkoutLibrary.all.first)
        #expect(AssistantMentionSearch.candidates(for: workout.name, in: app, limit: 40).contains { $0.zephyrLink == .workout(id: workout.id) })
        let ride = try #require(app.training.activities.max { $0.startDate < $1.startDate })
        #expect(AssistantMentionSearch.candidates(for: ride.name, in: app, limit: 80).contains { $0.zephyrLink == .activity(id: ride.id) })
    }

    @Test func aCardAndTheMentionPicker() throws {
        let app = AssistantPreview.session()
        let session = try #require(app.training.currentWeek?.sessions.first { $0.kind.isRide })
        let workout = try #require(WorkoutLibrary.all.first { $0.name.localizedCaseInsensitiveContains("sweet spot") })
        let text = "[a](\(ZephyrLink.session(id: session.id).url)) [b](\(ZephyrLink.workout(id: workout.id).url)) [c](zephyr://route/alpe-dhuez)"
        let cards = VStack { AssistantReferenceCards(text: text) }
            .padding().background(Theme.background).environment(app)
        try AssistantSnapshot.render(cards, name: "context-cards", size: CGSize(width: 420, height: 380))
        let chat = app.assistant.tabs.active
        chat.draft = "Can I ride @s"
        let composer = VStack { Spacer(); AssistantComposer(chat: chat) }.background(Theme.background).environment(app)
        try AssistantSnapshot.render(composer, name: "mention-picker", size: CGSize(width: 420, height: 480))
    }
}
