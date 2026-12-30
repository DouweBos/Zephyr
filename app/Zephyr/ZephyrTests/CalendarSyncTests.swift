import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct CalendarSyncTests {
    private func onApp(_ given: MockPlanCalendar? = nil) async -> (AppSession, MockPlanCalendar) {
        let calendar = given ?? MockPlanCalendar(access: .granted)
        let app = AppSession.mock(calendar: calendar)
        await app.calendarSync.turnOn()
        return (app, calendar)
    }

    private func ahead(_ app: AppSession) -> [PlannedSession] {
        let today = Calendar.training.startOfDay(for: app.training.now())
        return app.training.plan.weeks.flatMap(\.sessions).filter { $0.date >= today && $0.status != .skipped }
    }

    private func record(_ calendar: MockPlanCalendar, _ sessionID: String) -> PlanCalendarRecord? {
        calendar.records.values.first { $0.sessionID == sessionID }
    }

    @Test func eachSessionFromTodayBecomesOneAllDayEvent() async throws {
        let (app, calendar) = await onApp()
        let sessions = ahead(app)
        #expect(!sessions.isEmpty)
        #expect(calendar.records.count == sessions.count)
        for session in sessions {
            let event = try #require(record(calendar, session.id))
            #expect(event.title == session.title)
            #expect(event.day == Calendar.training.startOfDay(for: session.date))
            #expect(event.notes.contains("\(session.durationMinutes) min"))
            #expect(event.notes.contains(Format.tss(session.plannedTSS)))
            if let ride = session.rideTemplate { #expect(event.notes.hasPrefix(ride.summary)) }
        }
        #expect(app.calendarSync.sessionCount == sessions.count)
        let ride = try #require(sessions.first { $0.rideTemplate.map { $0.category != .endurance && $0.category != .recovery } ?? false })
        #expect(try #require(record(calendar, ride.id)).notes.contains(" W"))
    }

    @Test func strengthSessionsListTheirExercises() throws {
        _ = AppSession.mock()
        let template = try #require(WorkoutLibrary.catalog.strengthSessions.first)
        let session = PlannedSession(date: .now, kind: .strength(templateID: template.id), plannedTSS: 30,
                                     durationMinutes: template.durationMinutes, isKey: false)
        let event = PlanCalendar.event(for: session, ftp: 250, equipment: .gym)
        #expect(event.title == template.name)
        #expect(event.notes.contains("Exercises:"))
        let first = try #require(template.exercises.first)
        let name = try #require(StrengthLibrary.exercise(id: first.exerciseID)).variant(for: .gym).name
        #expect(event.notes.contains("\(name) \(first.sets) × \(first.reps)"))
        #expect(event.url.absoluteString == "zephyr://session/\(session.id)")
    }

    @Test func syncingTwiceWritesNothingTheSecondTime() async {
        let (app, calendar) = await onApp()
        let writes = calendar.writes
        await app.calendarSync.sync()
        #expect(calendar.writes == writes)
    }

    @Test func aSwapOrMoveUpdatesTheEventInPlace() async throws {
        let (app, calendar) = await onApp()
        let count = calendar.records.count
        let today = Calendar.training.startOfDay(for: app.training.now())
        let session = try #require(ahead(app).first { $0.date > today })
        let identifier = try #require(record(calendar, session.id)).identifier
        var week = try #require(app.training.week(containing: session))
        let index = try #require(week.sessions.firstIndex { $0.id == session.id })
        let otherTemplate = try #require(WorkoutLibrary.all.first { $0.id != session.kind.templateID })
        week.sessions[index].kind = .ride(templateID: otherTemplate.id, variant: .indoor)
        week.sessions[index].date = Calendar.training.date(byAdding: .day, value: 1, to: session.date) ?? session.date
        await app.training.restore([week])
        let writes = calendar.writes
        await app.calendarSync.sync()

        let moved = try #require(record(calendar, session.id))
        #expect(moved.identifier == identifier)
        #expect(moved.title == otherTemplate.name)
        #expect(moved.day == week.sessions[index].date)
        #expect(calendar.records.count == count)
        #expect(calendar.writes == writes + 1)
    }

    @Test func skippedAndDroppedSessionsLoseTheirEvents() async throws {
        let (app, calendar) = await onApp()
        let today = Calendar.training.startOfDay(for: app.training.now())
        let future = ahead(app).filter { $0.date > today }
        let skipped = try #require(future.first), dropped = try #require(future.last)
        #expect(skipped.id != dropped.id)
        for (session, drop) in [(skipped, false), (dropped, true)] {
            var week = try #require(app.training.week(containing: session))
            if drop {
                week.sessions.removeAll { $0.id == session.id }
            } else if let index = week.sessions.firstIndex(where: { $0.id == session.id }) {
                week.sessions[index].status = .skipped
            }
            await app.training.restore([week])
        }
        await app.calendarSync.sync()
        #expect(record(calendar, skipped.id) == nil && record(calendar, dropped.id) == nil)
        #expect(calendar.records.count == ahead(app).count)
    }

    @Test func neverTouchesEventsItDidNotWriteOrThePast() async throws {
        let calendar = MockPlanCalendar(access: .granted)
        let day = Calendar.training.startOfDay(for: .now)
        let tomorrow = day.addingTimeInterval(86_400 * 1.5), yesterday = day.addingTimeInterval(-86_400 * 0.5)
        let dentist = PlanCalendarRecord(identifier: "rider-1", sessionID: nil, title: "Dentist", day: tomorrow, notes: "")
        let past = PlanCalendarRecord(identifier: "old-1", sessionID: "gone-yesterday", title: "Old ride", day: yesterday, notes: "")
        let stale = PlanCalendarRecord(identifier: "old-2", sessionID: "gone-tomorrow", title: "Old ride", day: tomorrow, notes: "")
        [dentist, past, stale].forEach(calendar.seed)
        let (app, _) = await onApp(calendar)
        #expect(calendar.records["rider-1"] == dentist)
        #expect(calendar.records["old-1"] == past)
        #expect(calendar.records["old-2"] == nil)

        await app.calendarSync.turnOff(deletingCalendar: false)
        #expect(calendar.records == ["rider-1": dentist])
    }

    @Test func duplicateEventsForASessionCollapseToOne() {
        let day = Calendar.training.startOfDay(for: .now)
        let wanted = PlanCalendarEvent(sessionID: "s1", title: "Sweet Spot 3×12", day: day, notes: "notes")
        let first = PlanCalendarRecord(identifier: "a", sessionID: "s1", title: wanted.title, day: day, notes: "notes")
        var second = first
        second.identifier = "b"
        let diff = PlanCalendar.diff(desired: [wanted], existing: [second, first])
        #expect(diff.inserts.isEmpty && diff.updates.isEmpty)
        #expect(diff.deletes == ["b"])
    }

    @Test func eventLinksRoundTripTheSessionID() {
        #expect(PlanCalendar.sessionID(from: PlanCalendar.url(for: "week 1/ride")) == "week 1/ride")
        #expect(PlanCalendar.sessionID(from: URL(string: "https://example.com/session/1")) == nil)
        #expect(PlanCalendar.sessionID(from: nil) == nil)
    }

    @Test func ridersSharingAMacNeverTouchEachOthersEvents() {
        let sams = PlanCalendar.url(for: "s1", owner: "user_sam")
        #expect(PlanCalendar.sessionID(from: sams, owner: "user_sam") == "s1")
        #expect(PlanCalendar.sessionID(from: sams, owner: "user_alex") == nil)
        #expect(PlanCalendar.sessionID(from: sams) == nil)
        #expect(PlanCalendar.sessionID(from: PlanCalendar.url(for: "s1"), owner: "user_sam") == nil)
        // Alex's sync reads Sam's events as foreign, so it neither updates nor removes them.
        let day = Calendar.training.startOfDay(for: .now)
        let foreign = PlanCalendarRecord(identifier: "sam-1", sessionID: PlanCalendar.sessionID(from: sams, owner: "user_alex"),
                                         title: "Sweet Spot", day: day, notes: "")
        #expect(PlanCalendar.diff(desired: [], existing: [foreign]).isEmpty)
    }

    @Test func planChangesReachTheCalendar() async throws {
        let (app, calendar) = await onApp()
        app.calendarSync.settle = {}
        app.calendarSync.observePlan()
        let today = Calendar.training.startOfDay(for: app.training.now())
        let session = try #require(ahead(app).first { $0.date > today && $0.status == .planned })
        var week = try #require(app.training.week(containing: session))
        week.sessions.removeAll { $0.id == session.id }
        await app.training.restore([week])
        for _ in 0..<100 where record(calendar, session.id) != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(record(calendar, session.id) == nil)
    }

    @Test func optingInAsksForAccessAndFillsTheCalendar() async {
        let calendar = MockPlanCalendar()
        let app = AppSession.mock(calendar: calendar)
        #expect(!app.calendarSync.isEnabled && calendar.accessRequests == 0 && !calendar.calendarExists)
        await app.calendarSync.turnOn()
        #expect(calendar.accessRequests == 1)
        #expect(app.calendarSync.isEnabled && calendar.calendarExists)
        #expect(calendar.records.count == ahead(app).count)
    }

    @Test func refusedAccessLeavesItOffAndWritesNothing() async {
        let calendar = MockPlanCalendar(grants: false)
        let app = AppSession.mock(calendar: calendar)
        await app.calendarSync.turnOn()
        #expect(!app.calendarSync.isEnabled && app.calendarSync.isDenied)
        #expect(calendar.writes == 0 && calendar.records.isEmpty && !calendar.calendarExists)
        await app.calendarSync.sync()
        #expect(calendar.writes == 0)
    }

    @Test func turningOffRemovesZephyrsEventsAndOptionallyTheCalendar() async {
        let (app, calendar) = await onApp()
        #expect(!calendar.records.isEmpty)
        await app.calendarSync.turnOff(deletingCalendar: false)
        #expect(!app.calendarSync.isEnabled && calendar.records.isEmpty && calendar.calendarExists)

        await app.calendarSync.turnOn()
        #expect(!calendar.records.isEmpty)
        await app.calendarSync.turnOff(deletingCalendar: true)
        #expect(calendar.records.isEmpty && !calendar.calendarExists)
        // Off, plan changes write nothing.
        await app.training.replanTired()
        await app.calendarSync.sync()
        #expect(calendar.records.isEmpty)
    }

    @Test func theSettingsStatesRender() async throws {
        let off = AppSession.mock(calendar: MockPlanCalendar())
        try render(off, "calendar-settings-off")
        let (on, _) = await onApp()
        try render(on, "calendar-settings-on")
        let denied = AppSession.mock(calendar: MockPlanCalendar(access: .denied))
        await denied.calendarSync.turnOn()
        #expect(denied.calendarSync.isDenied)
        try render(denied, "calendar-settings-denied")
    }

    private func render(_ app: AppSession, _ name: String) throws {
        let view = Form { CalendarSettingsSection() }.formStyle(.grouped).environment(app)
        let host = NSHostingView(rootView: view.background(Theme.background).environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: 393, height: 300)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "calendar")
    }
}
