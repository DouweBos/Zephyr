// Mocks/MockPlanCalendar.swift
// Zephyr
//
// An in-memory Zephyr calendar for previews, tests and `-ZephyrMock YES`: logs the events it would write and never
// touches the rider's calendars.

import Foundation
import OSLog

@MainActor
final class MockPlanCalendar: PlanCalendarWriting {
    private(set) var access: PlanCalendarAccess
    var title = PlanCalendar.calendarTitle
    private let grants: Bool
    private(set) var accessRequests = 0
    /// Every event in the calendar by identifier, the rider's own included.
    private(set) var records: [String: PlanCalendarRecord] = [:]
    private(set) var calendarExists = false
    /// Inserts, updates and deletes written so far.
    private(set) var writes = 0
    private var nextID = 0
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "Calendar")

    /// `grants` false stands in for a rider who refuses access when asked.
    init(access: PlanCalendarAccess = .notDetermined, grants: Bool = true) {
        self.access = access
        self.grants = grants
    }

    func requestAccess() async throws -> Bool {
        accessRequests += 1
        if access == .notDetermined { access = grants ? .granted : .denied }
        return access == .granted
    }

    func events(from start: Date, to end: Date) throws -> [PlanCalendarRecord] {
        calendarExists = true
        return records.values.filter { $0.day >= start && $0.day < end }.sorted { $0.identifier < $1.identifier }
    }

    func apply(_ diff: PlanCalendarDiff) throws {
        for identifier in diff.deletes where records[identifier]?.sessionID != nil {
            Self.log.notice("remove \(identifier, privacy: .public): \(self.records[identifier]?.title ?? "", privacy: .public)")
            records[identifier] = nil
            writes += 1
        }
        for (identifier, event) in diff.updates where records[identifier]?.sessionID != nil {
            Self.log.notice("update \(Self.describe(event), privacy: .public)")
            records[identifier] = Self.record(event, identifier: identifier)
            writes += 1
        }
        for event in diff.inserts {
            nextID += 1
            Self.log.notice("add \(Self.describe(event), privacy: .public)")
            records["mock-\(nextID)"] = Self.record(event, identifier: "mock-\(nextID)")
            writes += 1
        }
    }

    func removeAll(deletingCalendar: Bool) throws {
        Self.log.notice("remove every Zephyr event\(deletingCalendar ? " and the calendar" : "", privacy: .public)")
        records = deletingCalendar ? [:] : records.filter { $0.value.sessionID == nil }
        if deletingCalendar { calendarExists = false }
    }

    /// An event already there: the rider's own, or one another device wrote.
    func seed(_ record: PlanCalendarRecord) {
        records[record.identifier] = record
    }

    private static func record(_ event: PlanCalendarEvent, identifier: String) -> PlanCalendarRecord {
        PlanCalendarRecord(identifier: identifier, sessionID: event.sessionID, title: event.title, day: event.day, notes: event.notes,
                           start: event.start)
    }

    private static func describe(_ event: PlanCalendarEvent) -> String {
        let when = event.start.map { "\($0.formatted(.iso8601)) for \(event.minutes) min, alert \(PlanCalendar.alertMinutes) min before" }
            ?? "all day"
        return "\(event.day.formatted(.iso8601.year().month().day())) \(when): \(event.title) [\(event.url.absoluteString)]"
    }
}
