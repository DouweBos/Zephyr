import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Plan, Today, Progress and the session and activity details: moving sessions, a done session's numbers, the block's
/// next milestone, imported rides scored on their sessions, sending one ride to the Garmin and the activity detail.
@MainActor
struct ScreensTests {
    private let calendar = Calendar.training

    static func render(_ view: some View, name: String, size: CGSize) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "screens")
    }

    /// This week with one easy 30-minute ride today, so moves don't depend on the weekday the tests run on.
    private func weekWithARideToday(_ app: AppSession) async throws -> (TrainingWeek, PlannedSession) {
        var week = try #require(app.training.currentWeek)
        let ride = PlannedSession(id: "today-ride", date: calendar.startOfDay(for: .now), kind: .ride(templateID: "end-60", variant: .indoor),
                                  plannedTSS: 30, durationMinutes: 30, isKey: false)
        week.sessions = week.sessions.filter { !calendar.isDateInToday($0.date) } + [ride]
        week.sessions.sort { $0.date < $1.date }
        await app.putWeeks([week])
        return (week, ride)
    }

    @Test func movingASessionGoesThroughThePlannerAndTodayFollows() async throws {
        let app = AppSession.mock()
        let (week, ride) = try await weekWithARideToday(app)
        #expect(app.training.todaysSessions.contains { $0.id == ride.id })
        let today = calendar.startOfDay(for: .now)
        let profile = app.training.profile
        if let later = week.days.first(where: { $0 > today && profile.minutes(on: Weekday(date: $0)) >= ride.durationMinutes
            && !week.sessions(on: $0).contains { $0.isKey } }) {
            await app.moveSession(ride.id, to: later)
            let moved = try #require(app.training.session(id: ride.id))
            #expect(calendar.isDate(moved.date, inSameDayAs: later))
            #expect(moved.swap?.kind == .move && moved.swap?.reason == "Moved by you")
            #expect(!app.training.todaysSessions.contains { $0.id == ride.id })
            #expect(app.toast?.hasPrefix("Moved") == true)
            // A later re-plan keeps the move rather than putting the session back on today.
            await app.training.refreshPlan()
            #expect(!app.training.todaysSessions.contains { $0.id == ride.id })
            #expect(SessionDetailView.swapMessage(try #require(moved.swap)) == "Moved by you from \(today.formatted(.dateTime.weekday(.wide))).")
        }
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        await app.moveSession(ride.id, to: yesterday)
        let refusal = week.contains(yesterday) ? "That day has gone." : "A session moves within its own week; the weeks after it are planned afresh."
        #expect(app.toast == refusal)
    }

    @Test func theAssistantsMoveLeavesTodayToo() async throws {
        let app = AppSession.mock()
        let (week, ride) = try await weekWithARideToday(app)
        let today = calendar.startOfDay(for: .now)
        guard let later = week.days.first(where: { $0 > today && app.training.profile.minutes(on: Weekday(date: $0)) >= 30
            && !week.sessions(on: $0).contains { $0.isKey } }) else { return }
        let outcome = await app.handle(.move(sessionID: ride.id, to: later, reason: "Moved with Claude"))
        guard case .done = outcome else { Issue.record("refused: \(outcome)"); return }
        #expect(!app.training.todaysSessions.contains { $0.id == ride.id })
    }

    @Test func aDoneSessionShowsItsRideOnToday() async throws {
        let app = AppSession.mock()
        let (_, ride) = try await weekWithARideToday(app)
        var activity = Fixtures.recordedRide(on: .now)
        activity.id = "done-today"
        activity.plannedSessionID = ride.id
        await app.training.addActivities([activity])
        let done = try #require(app.training.session(id: ride.id))
        #expect(done.status == .completed)
        #expect(app.training.activity(id: done.activityID)?.normalizedPower != nil)
        try Self.render(NavigationStack { TodayView() }.environment(app), name: "today-done-session", size: CGSize(width: 760, height: 1100))
    }

    @Test func theBlockCardNamesTheNextMilestone() throws {
        let app = AppSession.mock()
        let milestone = try #require(app.training.nextMilestone)
        #expect(milestone.date >= calendar.startOfDay(for: .now))
        let monday = calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000))
        let week = BlockMilestone(kind: .recoveryWeek, date: monday.addingTimeInterval(7 * 86_400), name: "Recovery week", sessionID: nil)
        let text = BlockProgressCard.milestoneText(week, now: monday.addingTimeInterval(86_400))
        #expect(text.hasPrefix("Next: Recovery week from ") && text.hasSuffix(", in 6 days."))
        let test = BlockMilestone(kind: .test, date: monday.addingTimeInterval(86_400), name: "FTP test", sessionID: "t")
        #expect(BlockProgressCard.milestoneText(test, now: monday).hasSuffix(", tomorrow."))
        try Self.render(BlockProgressCard(week: app.training.currentWeek, activities: app.training.activities,
                                          trend: app.training.fitnessTrend, milestone: milestone).padding().background(Theme.background),
                        name: "block-milestone", size: CGSize(width: 520, height: 300))
    }

    @Test func anImportedStravaRideIsScoredAgainstItsSession() async throws {
        let app = AppSession.mock()
        // A ride planned this week, made an interval session whatever the plan's loads chose for it.
        let planned = try #require(app.training.currentWeek?.sessions.first { $0.kind.isRide && $0.status == .planned })
        await app.training.swap(planned, for: try #require(WorkoutLibrary.template(id: "ss-3x10")))
        let session = try #require(app.training.session(id: planned.id))
        let template = try #require(session.rideTemplate)
        let ftp = app.training.ftp
        var power = [Double](repeating: 140, count: 600)
        for interval in WorkoutPlayer(template: template, ftp: ftp, variant: try #require(session.kind.variant)).intervals {
            for offset in 0..<interval.durationSec { power.append(interval.target(at: offset) * 1.01) }
        }
        let start = session.date.addingTimeInterval(8 * 3600)
        let ride = Activity(id: "strava-scored", source: .strava, externalId: "42", name: "Morning Ride", sport: .ride, startDate: start,
                            durationSec: power.count, streams: ActivityStreams(time: Array(power.indices), power: power),
                            plannedSessionID: session.id)
        await app.training.addActivities([ride])
        let done = try #require(app.training.session(id: session.id))
        let activity = try #require(app.training.activity(id: done.activityID))
        #expect(activity.compliance == nil)
        let compliance = try #require(app.training.compliance(of: activity, for: done))
        #expect(!compliance.intervals.isEmpty && compliance.hit == compliance.intervals.count)
        try Self.render(NavigationStack { SessionDetailView(sessionID: done.id) }.environment(app), name: "imported-compliance",
                        size: CGSize(width: 760, height: 1300))
    }

    @Test func anOutdoorRideGoesToTheGarminOnItsOwnDay() async throws {
        let backend = await BackendApp().loaded()
        let app = backend.app
        var session = try #require(app.training.plan.weeks.flatMap(\.sessions).first {
            $0.kind.isRide && $0.status == .planned && $0.date >= calendar.startOfDay(for: .now) })
        if !session.isOutdoorRide {
            await app.training.setVariant(.outdoor, for: session)
            session = try #require(app.training.session(id: session.id))
        }
        #expect(app.canSendToGarmin(session))
        await app.sendToGarmin(session)
        #expect(try backend.sent(to: .garmin).last?.ids == [session.id])
        #expect(app.toast?.hasPrefix("Sent ") == true)
        await app.training.setVariant(.indoor, for: session)
        #expect(!app.canSendToGarmin(try #require(app.training.session(id: session.id))))
    }

    @Test func anActivityOpensWithItsStreamsAndAStravaLink() async throws {
        let app = AppSession.mock()
        var ride = Fixtures.recordedRide(on: .now.addingTimeInterval(-86_400))
        ride.id = "strava-detail"
        ride.source = .strava
        ride.externalId = "16000000001"
        ride.name = "Evening Ride"
        await app.training.addActivities([ride])
        let activity = try #require(app.training.activity(id: ride.id))
        #expect(activity.stravaURL?.absoluteString == "https://www.strava.com/activities/16000000001")
        #expect(ActivitySeries.kinds(in: activity.streams).contains(.power))
        try Self.render(NavigationStack { ActivityDetailView(activityID: ride.id) }.environment(app), name: "activity-detail",
                        size: CGSize(width: 760, height: 1500))
    }

    @Test func healthOffOffersTheLinkToItsSettings() async {
        let app = AppSession.mock()
        let health = HealthStore(source: MockHealthSource(), training: app.training, defaults: nil)
        #expect(health.offersOptIn)
        await health.setEnabled(true)
        #expect(!health.offersOptIn)
        #expect(!HealthStore(source: nil, training: app.training, defaults: nil).offersOptIn)
    }
}
