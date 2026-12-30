import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct TodayTests {
    @Test func mockRiderHasAPlanAndHistory() {
        let app = AppSession.mock()
        #expect(app.training.onboarded)
        #expect(app.training.currentWeek != nil)
        #expect(app.training.activities.count > 50)
        #expect(app.training.ftp > 150)
    }

    @Test func notOnboardedShowsOnboarding() {
        let app = AppSession.mock(onboarded: false)
        #expect(app.showsOnboarding)
    }

    @Test func weatherSwapAppliesAndUndoes() async throws {
        let app = AppSession.mock()
        // The backend flags the fixture forecast's wet ride and offers swaps for it.
        let flagged = try #require(app.training.todayAnswer?.weather.first)
        let session = try #require(app.training.session(id: flagged.sessionId))
        let indoor = try #require(app.training.swapOptions(for: session).first)
        await app.training.swap(indoor, session: session, reason: "rain")
        #expect(app.training.session(id: session.id)?.swap != nil)
        await app.training.revertSwap(session: session)
        let reverted = try #require(app.training.session(id: session.id))
        #expect(reverted.swap == nil)
        #expect(reverted.kind == session.kind)
    }

    @Test func weatherFlagsOnlyTheNextFourDays() async {
        let app = AppSession.mock()
        await app.weather.refresh()
        let candidates = app.training.todaysSessions + app.training.upcoming
        let thresholds = app.training.profile.weather
        let horizon = Calendar.training.startOfDay(for: .now).addingTimeInterval(4 * 86_400)
        let soon = app.weather.flagged(in: candidates, thresholds: thresholds)
        let week = app.weather.flagged(in: candidates, thresholds: thresholds, days: 7)
        #expect(soon.allSatisfy { $0.0.date < horizon })
        #expect(week.filter { $0.0.date < horizon }.map(\.0.id) == soon.map(\.0.id))
    }

    @Test func tiredReplanReportsChangesOrKeepsAnEasyWeek() async {
        let app = AppSession.mock()
        let before = app.training.currentWeek?.plannedTSS ?? 0
        await app.handle(.replanTired)
        let after = app.training.currentWeek?.plannedTSS ?? 0
        #expect(after <= before)
        #expect(app.toast != nil)
    }

    @Test func importAddsNewRidesOnce() async {
        let app = AppSession.mock()
        // Strava is connected on the backend, with today's ride waiting there.
        await app.connections.refreshStatuses()
        let before = app.training.activities.count
        await app.connections.importActivities()
        let afterFirst = app.training.activities.count
        await app.connections.importActivities()
        #expect(afterFirst == before + 1)
        #expect(app.training.activities.count == afterFirst)
    }

    @Test func openSessionLaunchFlagPicksToday() {
        let app = AppSession.mock()
        app.openSession(app.training.todaysSessions.first?.id)
        #expect(app.openSessionID == app.training.todaysSessions.first?.id)
    }
}
