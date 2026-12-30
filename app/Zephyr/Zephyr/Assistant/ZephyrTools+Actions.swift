// Assistant/ZephyrTools+Actions.swift
// Zephyr
//
// The action tools. Each goes through `AppSession.handle(_:)` and returns a change id the panel can undo; skipping a
// session and easing the next days wait for the rider's yes in their next message.

import Foundation
import ZephyrKit

extension ZephyrTools {
    // swiftlint:disable:next cyclomatic_complexity
    func act(_ name: String, _ args: JSONValue, _ app: AppSession) async throws -> MCPToolResult {
        let command: PlanCommand
        switch name {
        case "replan_tired":
            if let ask = changes.confirmationNeeded(tool: name, args: args, token: string(args, "confirmation"),
                                                    question: "Ease the next days? Today's hard session becomes an easy spin.") {
                return MCPToolResult(text: ask)
            }
            command = .easeNextDays
        case "ride_indoors": command = .rideIndoors(sessionID: try required(args, "session_id"))
        case "shuffle_session": command = .shuffle(sessionID: try required(args, "session_id"))
        case "swap_workout": command = .swapWorkout(sessionID: try required(args, "session_id"), templateID: try required(args, "workout_id"))
        case "move_session":
            command = .move(sessionID: try required(args, "session_id"), to: try day(args, "day"),
                            reason: string(args, "reason") ?? "Moved with Claude")
        case "skip_session":
            let id = try required(args, "session_id")
            guard let session = app.training.session(id: id) else { throw ToolInputError("There's no session \(id); get_plan lists them.") }
            if let ask = changes.confirmationNeeded(tool: name, args: args, token: string(args, "confirmation"),
                                                    question: "Skip \(SessionReview.name(of: session)) on "
                                                        + "\(session.date.formatted(.dateTime.weekday(.wide)))?") {
                return MCPToolResult(text: ask)
            }
            command = .skip(sessionID: id, reason: string(args, "reason") ?? "")
        case "shape_training":
            let bias = try trainingBias(args, app)
            let question = bias.flatMap { ShapeTrainingModel.summary(of: $0) }.map { "Reshape your plan from today: \($0)?" }
                ?? "Clear your nudges and return the plan to its focus?"
            if let ask = changes.confirmationNeeded(tool: name, args: args, token: string(args, "confirmation"), question: question) {
                return MCPToolResult(text: ask)
            }
            command = .shapeTraining(bias)
        case "schedule_workout": command = .schedule(templateID: try required(args, "workout_id"), on: try day(args, "day"))
        case "open_in_zephyr":
            let text = try required(args, "link")
            guard let url = URL(string: text), let link = ZephyrLink(url: url) else {
                throw ToolInputError("Pass a zephyr:// link, e.g. zephyr://session/<id> or zephyr://screen/plan.")
            }
            command = .open(link)
        default:
            throw ToolInputError("Unknown tool \(name).")
        }
        switch await app.handle(command) {
        case .refused(let reason):
            return .error("Not done: \(reason)")
        case .done(let summary, let link, let warnings, let undo):
            var json: [String: JSONValue] = ["done": .string(summary)]
            if let link { json["link"] = .string(link.url.absoluteString) }
            if !warnings.isEmpty { json["planner_warnings"] = .array(warnings.map { .string($0) }) }
            if let undo {
                json["change_id"] = .string(changes.record(summary) { [weak app] in
                    guard let app else { return }
                    if case .refused(let reason) = await app.handle(undo) { throw ToolInputError(reason) }
                })
            }
            return .json(.object(json))
        }
    }
}

extension ZephyrTools {
    /// The nudges `shape_training` asks for, or nil to clear them.
    func trainingBias(_ args: JSONValue, _ app: AppSession) throws -> TrainingBias? {
        if args["clear"]?.boolValue == true { return nil }
        var bias = TrainingBias()
        for nudge in args["nudges"]?.arrayValue ?? [] {
            guard let raw = nudge["focus"]?.stringValue, let focus = NudgeFocus(rawValue: raw) else {
                throw ToolInputError("Each nudge needs a focus: \(NudgeFocus.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            bias.setAmount(nudge["amount"]?.intValue ?? 0, for: focus)
            bias.setIntensity(nudge["intensity"]?.intValue ?? 0, for: focus)
        }
        guard !bias.isNeutral else { throw ToolInputError("Give at least one nudge, or clear: true.") }
        let training = app.training
        if args["for_this_block"]?.boolValue == true {
            bias.setUntil(TrainingBias.blockEnd(anchor: training.plan.anchor, today: training.now()))
        }
        return bias
    }
}

extension ToolInputError: LocalizedError {
    var errorDescription: String? { message }
}
