// Assistant/ZephyrTools.swift
// Zephyr
//
// Zephyr's MCP tools over the rider's session: reads straight from the stores, changes only through
// `AppSession.handle(_:)`, each logged so the panel can offer Undo.

import Foundation
import ZephyrKit

final class ZephyrTools: MCPToolProvider {
    let tools: [MCPTool] = ZephyrToolCatalog.all
    /// Weak: the session owns the assistant that owns these tools.
    weak var app: AppSession?
    let changes: AssistantChangeLog

    init(app: AppSession, changes: AssistantChangeLog) {
        self.app = app
        self.changes = changes
    }

    func call(tool name: String, arguments: JSONValue) async -> MCPToolResult {
        do {
            guard let app else { throw ToolInputError("Zephyr isn't ready.") }
            guard app.isSignedIn else { throw ToolInputError("The rider isn't signed in to Zephyr, so there's no plan or history to read.") }
            if let result = try read(name, arguments, app) { return result }
            return try await act(name, arguments, app)
        } catch let error as ToolInputError {
            return .error(error.message)
        } catch {
            return .error(error.localizedDescription)
        }
    }

    // MARK: Arguments

    func string(_ args: JSONValue, _ key: String) -> String? {
        guard let value = args[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    func required(_ args: JSONValue, _ key: String) throws -> String {
        guard let value = string(args, key) else { throw ToolInputError("Missing \(key).") }
        return value
    }

    func int(_ args: JSONValue, _ key: String, default value: Int, in range: ClosedRange<Int>) -> Int {
        min(max(args[key]?.intValue ?? value, range.lowerBound), range.upperBound)
    }

    /// `YYYY-MM-DD` in the training calendar, or a full ISO date-time.
    func day(_ args: JSONValue, _ key: String) throws -> Date {
        let text = try required(args, key)
        let parts = text.split(separator: "-").compactMap { Int($0) }
        if parts.count == 3, let date = Calendar.training.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) {
            return date
        }
        if let date = ISO8601.parse(text) { return Calendar.training.startOfDay(for: date) }
        throw ToolInputError("\(key) must be a day as YYYY-MM-DD.")
    }

    // MARK: JSON

    static func number(_ value: Double?, places: Int = 0) -> JSONValue {
        guard let value, value.isFinite else { return .null }
        let scale = pow(10, Double(places))
        return .number((value * scale).rounded() / scale)
    }

    func sessionJSON(_ session: PlannedSession, _ app: AppSession) -> JSONValue {
        var json: [String: JSONValue] = [
            "id": .string(session.id), "day": .string(ISO8601.day(session.date)),
            "weekday": .string(session.date.formatted(.dateTime.weekday(.wide))),
            "name": .string(SessionReview.name(of: session)), "kind": .string(session.kind.isRide ? "ride" : "strength"),
            "minutes": .number(Double(session.durationMinutes)), "tss": Self.number(session.plannedTSS),
            "key": .bool(session.isKey), "status": .string(session.status.rawValue),
            "link": .string(ZephyrLink.session(id: session.id).url.absoluteString)
        ]
        if let variant = session.kind.variant { json["where"] = .string(variant == .indoor ? "indoor" : "outdoor") }
        if session.kind.isRide { json["workout_id"] = .string(session.kind.templateID) }
        if let note = session.note { json["planner_note"] = .string(note) }
        if let swap = session.swap {
            json["changed"] = ["how": .string(swap.kind.title), "reason": .string(swap.reason),
                               "was": .string(SessionReview.name(of: PlannedSession(date: swap.originalDate, kind: swap.originalKind,
                                                                                plannedTSS: swap.originalTSS, durationMinutes: swap.originalMinutes,
                                                                                isKey: false))),
                               "was_day": .string(ISO8601.day(swap.originalDate))]
        }
        if let id = session.activityID { json["activity_id"] = .string(id) }
        return .object(json)
    }

    func activityJSON(_ activity: Activity, ftp: Double) -> JSONValue {
        var json: [String: JSONValue] = [
            "id": .string(activity.id), "name": .string(activity.name), "date": .string(ISO8601.format(activity.startDate)),
            "sport": .string(activity.sport.rawValue), "minutes": .number(Double(activity.durationSec / 60)),
            "tss": Self.number(activity.tss), "source": .string(activity.source.rawValue),
            "link": .string(ZephyrLink.activity(id: activity.id).url.absoluteString)
        ]
        if let distance = activity.distanceM { json["km"] = Self.number(distance / 1000, places: 1) }
        if let elevation = activity.elevationM { json["elevation_m"] = Self.number(elevation) }
        if let np = activity.normalizedPower {
            json["normalized_power"] = Self.number(np)
            if ftp > 0 { json["intensity_factor"] = Self.number(np / ftp, places: 2) }
        }
        if let power = activity.avgPower { json["average_power"] = Self.number(power) }
        if let hr = activity.avgHeartRate { json["average_heart_rate"] = Self.number(hr) }
        if let planned = activity.plannedSessionID { json["planned_session_id"] = .string(planned) }
        return .object(json)
    }

    func workoutJSON(_ template: WorkoutTemplate, ftp: Double, steps: Bool) -> JSONValue {
        var json: [String: JSONValue] = [
            "id": .string(template.id), "name": .string(template.name), "category": .string(template.category.rawValue),
            "minutes": .number(Double(template.durationMinutes(for: .indoor))), "tss": Self.number(template.tss(for: .indoor)),
            "summary": .string(template.summary), "own": .bool(template.isCustom),
            "link": .string(ZephyrLink.workout(id: template.id).url.absoluteString)
        ]
        if steps {
            json["steps"] = .array(template.steps(for: .indoor).map { step in
                ["kind": .string(step.kind.rawValue), "seconds": .number(Double(step.durationSec)),
                 "percent_ftp": .string(step.powerLow == step.powerHigh ? "\(Int(step.powerLow * 100))"
                                        : "\(Int(step.powerLow * 100))-\(Int(step.powerHigh * 100))"),
                 "watts": .string("\(Int(step.powerLow * ftp))-\(Int(step.powerHigh * ftp))")]
            })
            let zones = template.zoneSeconds(for: .indoor)
            json["zone_minutes"] = .object(Dictionary(uniqueKeysWithValues: zones.enumerated().filter { $0.element > 0 }
                .map { ("Z\($0.offset + 1)", Self.number(Double($0.element) / 60, places: 1)) }))
        }
        return .object(json)
    }
}

struct ToolInputError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
