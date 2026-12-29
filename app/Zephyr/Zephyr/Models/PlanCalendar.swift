// Models/PlanCalendar.swift
// Zephyr
//
// Planned sessions as calendar events, and the diff against what the Zephyr calendar holds: no EventKit here, so the
// sync's logic is tested on plain values.

import Foundation
import ZephyrKit

/// One event as Zephyr wants it: all day on the session's day.
struct PlanCalendarEvent: Hashable, Sendable {
    var sessionID: String
    var title: String
    var day: Date
    var notes: String
    /// The rider whose plan it is, so riders sharing a Mac never touch each other's events.
    var owner: String?

    /// Marks the event as this rider's Zephyr event and opens Zephyr from Calendar.
    var url: URL { PlanCalendar.url(for: sessionID, owner: owner) }
}

/// An event already in the Zephyr calendar; `sessionID` is nil for one Zephyr didn't write for this rider.
struct PlanCalendarRecord: Hashable, Sendable {
    var identifier: String
    var sessionID: String?
    var title: String
    var day: Date
    var notes: String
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

    /// Every session from today on that isn't skipped.
    static func events(for plan: TrainingPlan, from today: Date, ftp: Double, equipment: Equipment = .home,
                       owner: String? = nil, calendar: Calendar = .training) -> [PlanCalendarEvent] {
        let start = calendar.startOfDay(for: today)
        return plan.weeks.flatMap(\.sessions)
            .filter { $0.date >= start && $0.status != .skipped }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
            .map { event(for: $0, ftp: ftp, equipment: equipment, owner: owner, calendar: calendar) }
    }

    static func event(for session: PlannedSession, ftp: Double, equipment: Equipment = .home, owner: String? = nil,
                      calendar: Calendar = .training) -> PlanCalendarEvent {
        PlanCalendarEvent(sessionID: session.id, title: session.title, day: calendar.startOfDay(for: session.date),
                          notes: notes(for: session, ftp: ftp, equipment: equipment), owner: owner)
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
            if record.title != event.title || record.notes != event.notes || !calendar.isDate(record.day, inSameDayAs: event.day) {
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
