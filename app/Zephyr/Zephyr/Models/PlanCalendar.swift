// Models/PlanCalendar.swift
// Zephyr
//
// The backend's calendar events for the plan, and the diff against what the Zephyr calendar holds: no EventKit here, so
// the sync's logic is tested on plain values.

import Foundation
import ZephyrKit

/// One event as Zephyr wants it: all day on the session's day, or a timed block when the rider set a training time.
struct PlanCalendarEvent: Hashable, Sendable {
    var sessionID: String
    var title: String
    var day: Date
    var notes: String
    /// When the block starts; nil is all day.
    var start: Date?
    var minutes: Int = 0
    /// The rider whose plan it is, so riders sharing a Mac never touch each other's events.
    var owner: String?

    /// Marks the event as this rider's Zephyr event and opens Zephyr from Calendar.
    var url: URL { PlanCalendar.url(for: sessionID, owner: owner) }
    var end: Date? { start?.addingTimeInterval(Double(max(minutes, 15)) * 60) }
    /// A timed block alerts ahead of it; an all-day event never does.
    var alertMinutes: Int? { start == nil ? nil : PlanCalendar.alertMinutes }
}

/// An event already in the Zephyr calendar; `sessionID` is nil for one Zephyr didn't write for this rider.
struct PlanCalendarRecord: Hashable, Sendable {
    var identifier: String
    var sessionID: String?
    var title: String
    var day: Date
    var notes: String
    /// A timed event's start; nil for an all-day one.
    var start: Date?
}

struct PlanCalendarDiff: Hashable, Sendable {
    var inserts: [PlanCalendarEvent] = []
    var updates: [(identifier: String, event: PlanCalendarEvent)] = []
    var deletes: [String] = []

    var isEmpty: Bool { inserts.isEmpty && updates.isEmpty && deletes.isEmpty }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.inserts == rhs.inserts && lhs.deletes == rhs.deletes
            && lhs.updates.map(\.identifier) == rhs.updates.map(\.identifier) && lhs.updates.map(\.event) == rhs.updates.map(\.event)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(inserts)
        hasher.combine(deletes)
        hasher.combine(updates.map(\.identifier))
    }
}

enum PlanCalendar {
    static let calendarTitle = "Zephyr"
    /// Half an hour's warning: time to change and fill bottles before a timed session (convention: Zephyr).
    static let alertMinutes = 30

    /// "Zephyr · Sam" for a known rider, so riders sharing a Mac each find their own calendar; "Zephyr" otherwise.
    static func calendarTitle(for riderName: String?) -> String {
        let first = riderName?.split(separator: " ").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return first.isEmpty ? calendarTitle : "\(calendarTitle) · \(first)"
    }
    static let urlPrefix = "zephyr://session/"

    static func url(for sessionID: String, owner: String? = nil) -> URL {
        var components = URLComponents()
        components.scheme = "zephyr"
        components.host = "session"
        components.path = "/" + sessionID
        if let owner { components.queryItems = [URLQueryItem(name: "rider", value: owner)] }
        return components.url ?? URL(fileURLWithPath: "/")
    }

    /// The session an event's link names, or nil for an event Zephyr didn't write for this rider.
    static func sessionID(from url: URL?, owner: String? = nil) -> String? {
        guard let url, url.absoluteString.hasPrefix(urlPrefix),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let rider = components.queryItems?.first { $0.name == "rider" }?.value
        let id = String(components.path.dropFirst())
        return rider == owner && !id.isEmpty ? id : nil
    }

    /// The backend's event for this rider's calendar; nil when its day doesn't parse.
    static func event(from answer: CalendarEventAnswer, owner: String? = nil) -> PlanCalendarEvent? {
        guard let day = ISO8601.parseDay(answer.day) else { return nil }
        return PlanCalendarEvent(sessionID: answer.sessionId, title: answer.title, day: day, notes: answer.notes,
                                 start: answer.start.flatMap(ISO8601.parse), minutes: answer.minutes, owner: owner)
    }

    /// The last day an existing event is looked for: well past the plan, so events a shorter plan dropped still go.
    static func searchEnd(for plan: TrainingPlan, from today: Date, calendar: Calendar = .training) -> Date {
        let planEnd = plan.weeks.map(\.start).max().flatMap { calendar.date(byAdding: .day, value: 7, to: $0) } ?? today
        return calendar.date(byAdding: .day, value: 366, to: max(planEnd, today)) ?? planEnd
    }

    /// Inserts what's missing, updates what changed in place, removes Zephyr's events no session wants and duplicates.
    /// Events Zephyr didn't write are never touched.
    static func diff(desired: [PlanCalendarEvent], existing: [PlanCalendarRecord], calendar: Calendar = .training) -> PlanCalendarDiff {
        var diff = PlanCalendarDiff()
        var byID: [String: PlanCalendarRecord] = [:]
        for record in existing.sorted(by: { $0.identifier < $1.identifier }) {
            guard let id = record.sessionID else { continue }
            if byID[id] == nil { byID[id] = record } else { diff.deletes.append(record.identifier) }
        }
        let wanted = Set(desired.map(\.sessionID))
        for event in desired {
            guard let record = byID[event.sessionID] else {
                diff.inserts.append(event)
                continue
            }
            if record.title != event.title || record.notes != event.notes || !calendar.isDate(record.day, inSameDayAs: event.day)
                || record.start != event.start {
                diff.updates.append((record.identifier, event))
            }
        }
        diff.deletes += byID.values.filter { !wanted.contains($0.sessionID ?? "") }.map(\.identifier).sorted()
        return diff
    }
}
