// Models/PlanCalendar.swift
// Zephyr
//
// Planned sessions as calendar events, and the diff against what the Zephyr calendar holds: no EventKit here, so the
// sync's logic is tested on plain values.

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

    /// Every session from today on that isn't skipped. A day with a training time gets timed blocks one after another
    /// (rides before strength); a finished session says it's done with its ride's numbers.
    static func events(for plan: TrainingPlan, from today: Date, ftp: Double, equipment: Equipment = .home,
                       owner: String? = nil, times: [Weekday: Int]? = nil, activities: [Activity] = [],
                       calendar: Calendar = .training) -> [PlanCalendarEvent] {
        let start = calendar.startOfDay(for: today)
        let byID = Dictionary(activities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sessions = plan.weeks.flatMap(\.sessions)
            .filter { $0.date >= start && $0.status != .skipped }
            .sorted { ($0.date, $0.kind.isStrength ? 1 : 0, $0.id) < ($1.date, $1.kind.isStrength ? 1 : 0, $1.id) }
        var next: [Date: Date] = [:]
        return sessions.map { session in
            var event = event(for: session, ftp: ftp, equipment: equipment, owner: owner,
                              activity: session.activityID.flatMap { byID[$0] }, calendar: calendar)
            if let minute = times?[Weekday(date: session.date, calendar: calendar)],
               let first = calendar.date(byAdding: .minute, value: minute, to: event.day) {
                let begins = next[event.day] ?? first
                event.start = begins
                next[event.day] = begins.addingTimeInterval(Double(event.minutes) * 60)
            }
            return event
        }
    }

    static func event(for session: PlannedSession, ftp: Double, equipment: Equipment = .home, owner: String? = nil,
                      activity: Activity? = nil, calendar: Calendar = .training) -> PlanCalendarEvent {
        let done = session.status == .completed
        var notes = notes(for: session, ftp: ftp, equipment: equipment)
        if done { notes = doneLine(activity) + "\n\n" + notes }
        let minutes = done ? (activity.map { $0.durationSec / 60 } ?? session.durationMinutes) : session.durationMinutes
        return PlanCalendarEvent(sessionID: session.id, title: done ? "Done: \(session.title)" : session.title,
                                 day: calendar.startOfDay(for: session.date), notes: notes, minutes: minutes, owner: owner)
    }

    /// "Done: 1:02:15 · 78 TSS · 215 W avg · 142 bpm avg · 31.4 km", from what the activity recorded.
    static func doneLine(_ activity: Activity?) -> String {
        guard let activity else { return "Done." }
        var parts = [Format.clock(activity.durationSec)]
        if let tss = activity.tss { parts.append(Format.tss(tss)) }
        if let power = activity.avgPower { parts.append("\(Int(power.rounded())) W avg") }
        if let np = activity.normalizedPower { parts.append("\(Int(np.rounded())) W NP") }
        if let hr = activity.avgHeartRate { parts.append("\(Int(hr.rounded())) bpm avg") }
        if let metres = activity.distanceM, metres > 0 {
            parts.append("\((metres / 1000).formatted(.number.precision(.fractionLength(1)))) km")
        }
        return "Done: " + parts.joined(separator: " · ")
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

    // MARK: - Notes

    static func notes(for session: PlannedSession, ftp: Double, equipment: Equipment = .home) -> String {
        var lines: [String] = []
        if let ride = session.rideTemplate {
            lines.append(ride.summary)
            lines.append(facts(session))
            let efforts = mainEfforts(ride, variant: session.kind.variant ?? .outdoor, ftp: ftp)
            if !efforts.isEmpty { lines.append("Main efforts:\n" + efforts.map { "• \($0)" }.joined(separator: "\n")) }
        } else if let strength = session.strengthTemplate {
            lines.append(strength.summary)
            lines.append(facts(session))
            let exercises = strength.exercises.map { item in
                let name = StrengthLibrary.exercise(id: item.exerciseID)?.variant(for: equipment).name ?? item.exerciseID
                return "• \(name) \(item.sets) × \(item.reps)\(item.isTimed ? " s" : "")"
            }
            if !exercises.isEmpty { lines.append("Exercises:\n" + exercises.joined(separator: "\n")) }
        } else {
            lines.append(facts(session))
        }
        lines.append("Planned by Zephyr, which keeps this event up to date with your plan.")
        return lines.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func facts(_ session: PlannedSession) -> String {
        var parts = ["\(session.durationMinutes) min", Format.tss(session.plannedTSS)]
        if let variant = session.kind.variant { parts.append(variant.title) } else { parts.append(session.categoryTitle) }
        return parts.joined(separator: " · ")
    }

    /// The work steps, repeats folded, with watts at the rider's FTP: at most four lines.
    private static func mainEfforts(_ template: WorkoutTemplate, variant: RideVariant, ftp: Double) -> [String] {
        let breakdown = WorkoutBreakdown(template: template, variant: variant)
        var lines: [String] = []
        for block in breakdown.blocks {
            let work = block.steps.filter { $0.kind == .interval || ($0.kind == .steady && $0.zone.index >= 3) }
            guard let step = work.first else { continue }
            let target: String = if step.allOut {
                "all out"
            } else if step.freeRide {
                "as you like"
            } else if let watts = step.watts(ftp: ftp) {
                watts.lowerBound == watts.upperBound ? "\(watts.lowerBound) W" : "\(watts.lowerBound)–\(watts.upperBound) W"
            } else {
                step.zone.name
            }
            let length = Self.length(step.durationSec)
            lines.append(block.repeats > 1 ? "\(block.repeats) × \(length) at \(target)" : "\(length) at \(target)")
        }
        return Array(lines.prefix(4))
    }

    private static func length(_ seconds: Int) -> String {
        seconds % 60 == 0 ? "\(seconds / 60) min" : seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min \(seconds % 60) s"
    }
}
