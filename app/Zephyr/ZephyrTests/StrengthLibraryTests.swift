import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct StrengthLibraryTests {
    @Test func theLibraryListsEveryStrengthSessionAndFilters() {
        let all = StrengthLibrary.sessions
        let bodyweightOnly = all.filter { $0.equipment == [.none] }
        #expect(!bodyweightOnly.isEmpty)
        var filter = StrengthLibraryFilter(equipment: .gym)
        #expect(filter.sessions(all).count == all.count - bodyweightOnly.count)
        filter.equipment = .none
        #expect(filter.sessions(all).count == all.count)
        filter.length = .upTo30
        #expect(filter.sessions(all).allSatisfy { $0.durationMinutes <= 30 })
        filter.focus = .mobility
        #expect(!filter.sessions(all).isEmpty && filter.sessions(all).allSatisfy { $0.focus == .mobility })
        filter.clear()
        #expect(!filter.isFiltering)
        // Exercises read in the chosen equipment's variant.
        let squat = StrengthLibrary.exercise(id: "squat")
        #expect(squat?.variant(for: .gym).name != squat?.variant(for: .none).name)
        let grouped: Int = StrengthLibraryFilter.exercisesByPattern(StrengthLibrary.exercises).map(\.exercises.count).reduce(0, +)
        #expect(grouped == StrengthLibrary.exercises.count)
    }

    @Test func aPlannedStrengthSessionReadsItsLengthAndFocus() throws {
        let app = AppSession.mock()
        let session = try #require(app.training.plan.weeks.flatMap(\.sessions).first { $0.strengthTemplate != nil })
        let template = try #require(session.strengthTemplate)
        let subtitle = SessionCard.subtitle(session)
        #expect(subtitle.hasPrefix(Format.minutes(session.durationMinutes)))
        #expect(subtitle.hasSuffix(template.focus.title))
    }

    @Test func startingFromTheLibraryOpensThePlayerUnplanned() async throws {
        let app = AppSession.mock(signedIn: true)
        let template = try #require(StrengthLibrary.session(id: "str-bodyweight-a"))
        app.startStrength(template: template)
        let target = try #require(app.strength)
        #expect(target.session == nil && target.template.id == template.id)
        let model = StrengthSessionModel(template: template, equipment: .none, history: [])
        model.completeCurrentSet()
        await app.logStrength(model.log())
        let activity = try #require(app.training.activities.last { $0.sport == .strength })
        #expect(activity.plannedSessionID == nil && activity.strength?.templateID == template.id)

        let signedOut = AppSession.mock(signedIn: false)
        signedOut.startStrength(template: template)
        #expect(signedOut.strength == nil && signedOut.showsSignIn)
    }

    @Test func startingAPlannedSessionOpensThePlayerOnIt() async throws {
        let app = AppSession.mock(signedIn: true)
        let today = Calendar.training.startOfDay(for: app.training.now())
        let session = try #require(app.training.plan.weeks.flatMap(\.sessions)
            .first { $0.strengthTemplate != nil && $0.date >= today })
        app.startStrength(session)
        let target = try #require(app.strength)
        #expect(target.session?.id == session.id && target.template.id == session.strengthTemplate?.id)
        let model = StrengthSessionModel(template: target.template, equipment: .gym, history: [])
        model.completeCurrentSet()
        await app.logStrength(model.log())
        #expect(app.training.activities.last { $0.sport == .strength }?.plannedSessionID == session.id)
    }

    @Test func progressListsTheRecentStrengthSessions() async throws {
        let app = AppSession.mock(signedIn: true)
        let template = try #require(StrengthLibrary.session(id: "str-foundation-a"))
        let model = StrengthSessionModel(template: template, equipment: app.training.profile.equipment, history: [])
        for _ in 0..<3 { model.completeCurrentSet() }
        await app.logStrength(model.log())
        await app.training.refresh()
        let strength = try #require(app.training.strengthProgress)
        #expect(strength.last28Days >= 1)
        #expect(strength.recent.first?.templateID == template.id)
        #expect(strength.recent.first?.completedSets == 3)
        try ScreensTests.render(StrengthProgressCard(answer: strength).padding(), name: "strength-progress",
                                size: CGSize(width: 520, height: 360))
    }

    @Test func aStrengthActivityShowsItsSets() async throws {
        let app = AppSession.mock(signedIn: true)
        let template = try #require(StrengthLibrary.session(id: "str-foundation-a"))
        let model = StrengthSessionModel(template: template, equipment: .gym, history: [])
        model.substitute(1, with: "incline-press")
        model.skip(2)
        for _ in 0..<5 { model.completeCurrentSet() }
        let activity = await app.training.logStrength(model.log(), sessionID: nil)
        let log = try #require(activity.strength)
        #expect(log.completedSets == 5)
        let done: [SetLog] = log.exercises.prefix(2).flatMap(\.sets).filter(\.completed)
        let volume: Double = done.reduce(0) { $0 + Double($1.reps) * $1.weightKg }
        #expect(log.totalVolumeKg == volume)
        // It counts toward load as any activity does.
        #expect((app.training.activity(id: activity.id)?.tss ?? 0) > 0)
        try ScreensTests.render(StrengthSetsCard(log: log, equipment: .gym).padding(), name: "strength-sets",
                                size: CGSize(width: 520, height: 520))
    }
}
