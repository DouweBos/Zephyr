// Domain/EventKitPlanCalendar.swift
// Zephyr
//
// Zephyr's own calendar through EventKit. Full access, because write-only can't make a calendar or read events back to
// update and remove them. Only events carrying Zephyr's session link are ever changed.

import EventKit
import Foundation

@MainActor
final class EventKitPlanCalendar: PlanCalendarWriting {
    private let store = EKEventStore()
    private let defaults: UserDefaults
    /// The rider whose events these are: another rider's on this Mac read as not Zephyr's.
    private let owner: String?
    var title = PlanCalendar.calendarTitle
    static let calendarKey = "ZephyrPlanCalendarIdentifier"

    init(defaults: UserDefaults, owner: String?) {
        self.defaults = defaults
        self.owner = owner
    }

    var access: PlanCalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    func requestAccess() async throws -> Bool {
        try await store.requestFullAccessToEvents()
    }

    func events(from start: Date, to end: Date) throws -> [PlanCalendarRecord] {
        let calendar = try zephyrCalendar()
        return Self.spans(from: start, to: end).flatMap { span in
            store.events(matching: store.predicateForEvents(withStart: span.start, end: span.end, calendars: [calendar]))
        }
        .map { event in
            PlanCalendarRecord(identifier: event.eventIdentifier, sessionID: PlanCalendar.sessionID(from: event.url, owner: owner),
                               title: event.title ?? "", day: event.startDate, notes: event.notes ?? "",
                               start: event.isAllDay ? nil : event.startDate)
        }
        .reduce(into: [String: PlanCalendarRecord]()) { $0[$1.identifier] = $1 }
        .values.sorted { $0.identifier < $1.identifier }
    }

    func apply(_ diff: PlanCalendarDiff) throws {
        let calendar = try zephyrCalendar()
        for identifier in diff.deletes {
            guard let event = store.event(withIdentifier: identifier), PlanCalendar.sessionID(from: event.url, owner: owner) != nil else { continue }
            try store.remove(event, span: .thisEvent, commit: false)
        }
        for (identifier, wanted) in diff.updates {
            guard let event = store.event(withIdentifier: identifier), PlanCalendar.sessionID(from: event.url, owner: owner) != nil else { continue }
            fill(event, with: wanted)
            try store.save(event, span: .thisEvent, commit: false)
        }
        for wanted in diff.inserts {
            let event = EKEvent(eventStore: store)
            event.calendar = calendar
            fill(event, with: wanted)
            try store.save(event, span: .thisEvent, commit: false)
        }
        try store.commit()
    }

    func removeAll(deletingCalendar: Bool) throws {
        guard let calendar = storedCalendar() else { return }
        if deletingCalendar {
            try store.removeCalendar(calendar, commit: true)
            defaults.removeObject(forKey: Self.calendarKey)
            return
        }
        // EventKit searches at most four years at a time: two spans either side of today cover anything Zephyr wrote.
        let now = Date.now
        let back = now.addingTimeInterval(-4 * 365 * 86_400), ahead = now.addingTimeInterval(4 * 365 * 86_400)
        for span in [(back, now), (now, ahead)] {
            let predicate = store.predicateForEvents(withStart: span.0, end: span.1, calendars: [calendar])
            for event in store.events(matching: predicate) where PlanCalendar.sessionID(from: event.url, owner: owner) != nil {
                try store.remove(event, span: .thisEvent, commit: false)
            }
        }
        try store.commit()
    }

    private func fill(_ event: EKEvent, with wanted: PlanCalendarEvent) {
        event.title = wanted.title
        if let start = wanted.start, let end = wanted.end {
            event.isAllDay = false
            event.startDate = start
            event.endDate = end
        } else {
            event.isAllDay = true
            event.startDate = wanted.day
            event.endDate = wanted.day
        }
        event.alarms = wanted.alertMinutes.map { [EKAlarm(relativeOffset: -Double($0) * 60)] }
        event.notes = wanted.notes
        event.url = wanted.url
    }

    private func storedCalendar() -> EKCalendar? {
        defaults.string(forKey: Self.calendarKey).flatMap(store.calendar(withIdentifier:))
    }

    /// The calendar made before, else one called Zephyr already holding this rider's events (iCloud from another device),
    /// else a new one beside the default calendar.
    private func zephyrCalendar() throws -> EKCalendar {
        if let calendar = storedCalendar() {
            // Follows the rider's name if it changes.
            if calendar.title != title, calendar.allowsContentModifications {
                calendar.title = title
                try store.saveCalendar(calendar, commit: true)
            }
            return calendar
        }
        if let adopted = store.calendars(for: .event).first(where: { $0.title.hasPrefix(PlanCalendar.calendarTitle)
            && $0.allowsContentModifications && holdsZephyrEvents($0) }) {
            defaults.set(adopted.calendarIdentifier, forKey: Self.calendarKey)
            return adopted
        }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = title
        guard let source = store.defaultCalendarForNewEvents?.source
            ?? store.sources.first(where: { $0.sourceType == .calDAV || $0.sourceType == .local }) else {
            throw PlanCalendarError.noSource
        }
        calendar.source = source
        try store.saveCalendar(calendar, commit: true)
        defaults.set(calendar.calendarIdentifier, forKey: Self.calendarKey)
        return calendar
    }

    private func holdsZephyrEvents(_ calendar: EKCalendar) -> Bool {
        let now = Date.now
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-30 * 86_400),
                                                 end: now.addingTimeInterval(120 * 86_400), calendars: [calendar])
        return store.events(matching: predicate).contains { PlanCalendar.sessionID(from: $0.url, owner: owner) != nil }
    }

    /// Splits a range into EventKit's searchable spans.
    private static func spans(from start: Date, to end: Date) -> [(start: Date, end: Date)] {
        let step: TimeInterval = 3 * 365 * 86_400
        return stride(from: start.timeIntervalSinceReferenceDate, to: end.timeIntervalSinceReferenceDate, by: step).map {
            (Date(timeIntervalSinceReferenceDate: $0), min(end, Date(timeIntervalSinceReferenceDate: $0 + step)))
        }
    }
}

enum PlanCalendarError: LocalizedError {
    case noSource

    var errorDescription: String? {
        switch self {
        case .noSource: "There's no calendar account to add the Zephyr calendar to. Add one in Calendar first."
        }
    }
}
