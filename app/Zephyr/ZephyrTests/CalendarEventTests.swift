import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Plan in your calendar's riders' names, and the backend's events (titles, notes, times) written as they come.
@MainActor
struct CalendarEventTests {
    private let monday = Calendar.training.date(from: DateComponents(year: 2026, month: 12, day: 28)) ?? .now

    @Test func eachRidersCalendarCarriesTheirName() async {
        _ = AppSession.mock()
        #expect(PlanCalendar.calendarTitle(for: "Sam Rider") == "Zephyr · Sam")
        #expect(PlanCalendar.calendarTitle(for: nil) == "Zephyr")
        #expect(PlanCalendar.calendarTitle(for: " ") == "Zephyr")

        let sam = MockPlanCalendar(access: .granted), alex = MockPlanCalendar(access: .granted)
        let app = AppSession.mock()
        _ = CalendarSyncStore(calendar: sam, training: app.training, defaults: nil, owner: "sam", riderName: "Sam")
        _ = CalendarSyncStore(calendar: alex, training: app.training, defaults: nil, owner: "alex", riderName: "Alex Rider")
        #expect(sam.title == "Zephyr · Sam")
        #expect(alex.title == "Zephyr · Alex")
    }

    @Test func theBackendsEventsBecomeTimedBlocksWithAlerts() throws {
        let timed = CalendarEventAnswer(sessionId: "ride-1", title: "Threshold", day: "2026-12-29", notes: "notes", minutes: 75,
                                        start: "2026-12-29T17:30:00Z")
        let block = try #require(PlanCalendar.event(from: timed, owner: "sam"))
        #expect(block.day == monday.addingTimeInterval(86_400))
        #expect(block.start == ISO8601.parse("2026-12-29T17:30:00Z"))
        #expect(block.end == block.start?.addingTimeInterval(75 * 60))
        #expect(block.alertMinutes == 30)
        #expect(block.url == PlanCalendar.url(for: "ride-1", owner: "sam"))
        let allDay = try #require(PlanCalendar.event(from: CalendarEventAnswer(sessionId: "ride-2", title: "Threshold", day: "2026-12-30",
                                                                               notes: "notes", minutes: 75)))
        #expect(allDay.start == nil && allDay.alertMinutes == nil)
        #expect(PlanCalendar.event(from: CalendarEventAnswer(sessionId: "x", title: "", day: "soon", notes: "", minutes: 0)) == nil)
    }

    @Test func aChangedTitleOrTimeRewritesTheEventInPlace() {
        let day = monday.addingTimeInterval(86_400)
        let record = PlanCalendarRecord(identifier: "e1", sessionID: "ride-1", title: "Threshold", day: day, notes: "notes")
        let same = PlanCalendarEvent(sessionID: "ride-1", title: "Threshold", day: day, notes: "notes")
        #expect(PlanCalendar.diff(desired: [same], existing: [record]).isEmpty)
        var done = same
        done.title = "Done: Threshold"
        var timed = same
        timed.start = day.addingTimeInterval((18 * 60 + 30) * 60)
        for event in [done, timed] {
            let diff = PlanCalendar.diff(desired: [event], existing: [record])
            #expect(diff.updates.map(\.identifier) == ["e1"])
            #expect(diff.inserts.isEmpty && diff.deletes.isEmpty)
        }
    }

    @Test func theStoreWritesTimedBlocksOnceTheRiderSetsTimes() async throws {
        let calendar = MockPlanCalendar(access: .granted)
        let app = AppSession.mock(calendar: calendar)
        await app.calendarSync.turnOn()
        #expect(calendar.records.values.allSatisfy { $0.start == nil })
        await app.training.updateProfile { $0.trainingTimes = AvailabilityEditor.defaultTimes }
        await app.calendarSync.sync()
        let today = Calendar.training.startOfDay(for: app.training.now())
        let timed = calendar.records.values.filter { record in
            app.training.profile.minutes(on: Weekday(date: record.day)) > 0 && record.day >= today
        }
        #expect(!timed.isEmpty)
        #expect(timed.allSatisfy { $0.start != nil })
    }
}
