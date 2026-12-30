import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Plan in your calendar's riders' names, done events and training times.
@MainActor
struct CalendarEventTests {
    private let monday = Calendar.training.date(from: DateComponents(year: 2026, month: 12, day: 28)) ?? .now

    private func plan(_ sessions: [PlannedSession]) -> TrainingPlan {
        TrainingPlan(anchor: monday, weeks: [TrainingWeek(start: monday, phase: .base, cycle: 1, weekInCycle: 1, targetTSS: 300,
                                                          sessions: sessions)])
    }

    private func ride(_ day: Int, status: SessionStatus = .planned, activityID: String? = nil) throws -> PlannedSession {
        let template = try #require(WorkoutLibrary.all.first { $0.category == .threshold })
        return PlannedSession(id: "ride-\(day)", date: monday.addingTimeInterval(Double(day) * 86_400),
                              kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: 80, durationMinutes: 75,
                              status: status, isKey: true, activityID: activityID)
    }

    private func strength(_ day: Int) throws -> PlannedSession {
        let template = try #require(WorkoutLibrary.catalog.strengthSessions.first)
        return PlannedSession(id: "strength-\(day)", date: monday.addingTimeInterval(Double(day) * 86_400),
                              kind: .strength(templateID: template.id), plannedTSS: 30, durationMinutes: 40, isKey: false)
    }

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

    @Test func aFinishedSessionSaysDoneWithTheRidesNumbers() throws {
        _ = AppSession.mock()
        let activity = Activity(id: "a1", source: .zephyr, name: "Threshold", sport: .virtualRide, startDate: monday,
                                durationSec: 3_735, distanceM: 31_400, avgPower: 215, normalizedPower: 232, avgHeartRate: 142,
                                tss: 78)
        let done = try ride(0, status: .completed, activityID: "a1")
        let events = PlanCalendar.events(for: plan([done, try ride(2)]), from: monday, ftp: 250, activities: [activity])
        let event = try #require(events.first { $0.sessionID == done.id })
        #expect(event.title == "Done: \(done.title)")
        let first = try #require(event.notes.split(separator: "\n").first)
        let km = 31.4.formatted(.number.precision(.fractionLength(1)))
        #expect(first == "Done: \(Format.clock(3_735)) · 78 TSS · 215 W avg · 232 W NP · 142 bpm avg · \(km) km")
        #expect(event.notes.contains("75 min"))
        let planned = try #require(events.first { $0.sessionID == "ride-2" })
        #expect(planned.title == (try ride(2)).title)
        // Finishing it rewrites the event in place.
        let before = PlanCalendar.events(for: plan([try ride(0), try ride(2)]), from: monday, ftp: 250)
        let record = PlanCalendarRecord(identifier: "e1", sessionID: done.id, title: before[0].title, day: before[0].day,
                                        notes: before[0].notes)
        let diff = PlanCalendar.diff(desired: events, existing: [record])
        #expect(diff.updates.map(\.identifier) == ["e1"])
    }

    @Test func trainingTimesMakeTimedBlocksWithAlerts() throws {
        _ = AppSession.mock()
        let sessions = [try strength(1), try ride(1), try ride(2)]
        let times: [Weekday: Int] = [.tuesday: 18 * 60 + 30]
        let events = PlanCalendar.events(for: plan(sessions), from: monday, ftp: 250, times: times)
        let tuesday = monday.addingTimeInterval(86_400)
        let rideBlock = try #require(events.first { $0.sessionID == "ride-1" })
        let strengthBlock = try #require(events.first { $0.sessionID == "strength-1" })
        #expect(rideBlock.start == tuesday.addingTimeInterval((18 * 60 + 30) * 60))
        #expect(rideBlock.end == rideBlock.start?.addingTimeInterval(75 * 60))
        #expect(strengthBlock.start == rideBlock.end)
        #expect(rideBlock.alertMinutes == 30)
        let wednesday = try #require(events.first { $0.sessionID == "ride-2" })
        #expect(wednesday.start == nil)
        #expect(wednesday.alertMinutes == nil)
        // Setting a time moves an all-day event to its block in place.
        let allDay = PlanCalendar.events(for: plan(sessions), from: monday, ftp: 250)
        let records = allDay.enumerated().map { index, event in
            PlanCalendarRecord(identifier: "e\(index)", sessionID: event.sessionID, title: event.title, day: event.day, notes: event.notes)
        }
        let diff = PlanCalendar.diff(desired: events, existing: records)
        #expect(Set(diff.updates.map(\.event.sessionID)) == ["ride-1", "strength-1"])
        #expect(diff.inserts.isEmpty && diff.deletes.isEmpty)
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
