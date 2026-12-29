// Assistant/TranscriptItem.swift
// Zephyr
//
// What a chat with the assistant holds: the rider's messages, Claude's answers, its tool calls and each turn's footer.

import Foundation
import ZephyrKit

struct ToolCallItem: Hashable, Codable {
    enum Status: Hashable, Codable { case running, done, failed }

    var id: String
    var name: String
    var input: JSONValue
    var result: String?
    var status: Status

    /// The tool's own name without the `mcp__zephyr__` prefix, or the built-in's (WebSearch, Read).
    var tool: String {
        let prefix = "mcp__\(ClaudeRunConfiguration.serverName)__"
        return name.hasPrefix(prefix) ? String(name.dropFirst(prefix.count)) : name
    }

    var title: String { ZephyrToolSummary.title(tool: tool, input: input, running: status == .running) }
    var symbol: String { ZephyrToolSummary.symbol(tool: tool) }

    /// The change a plan action made, for its Undo.
    var changeID: String? {
        guard status == .done, let result else { return nil }
        return (try? JSONValue.parse(result))?["change_id"]?.stringValue
    }

    /// A destructive action waiting for the rider's yes.
    var awaitsConfirmation: Bool {
        result?.hasPrefix("Not done") == true
    }
}

struct TranscriptItem: Identifiable, Hashable, Codable {
    enum Kind: Hashable, Codable {
        case user(String)
        case assistant(String)
        case tool(ToolCallItem)
        /// What a finished turn cost and took.
        case footer(cost: Double?, seconds: Double?)
    }

    let id: UUID
    var kind: Kind

    init(_ kind: Kind, id: UUID = UUID()) {
        self.id = id
        self.kind = kind
    }
}

/// What went wrong, so the banner can offer the right fix.
enum AssistantIssue: Equatable {
    case noAccount
    case missingCLI(String)
    case reauth(ClaudeAccount)
    case rateLimited
    case failed(String)
}

/// What each tool call reads as in the transcript: "Reading your plan", then "Read your plan".
enum ZephyrToolSummary {
    static func title(tool: String, input: JSONValue, running: Bool) -> String {
        let (doing, done) = phrases(tool, input)
        return running ? doing : done
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func phrases(_ tool: String, _ input: JSONValue) -> (String, String) {
        switch tool {
        case "get_today": ("Looking at today", "Looked at today")
        case "get_plan": ("Reading your plan", "Read your plan")
        case "get_session": ("Reading the session", "Read the session")
        case "why_plan_changed": ("Checking what the planner changed", "Checked what the planner changed")
        case "list_activities": ("Looking through your rides", "Looked through your rides")
        case "get_activity": ("Reading the ride", "Read the ride")
        case "get_fitness": ("Reading your fitness", "Read your fitness")
        case "get_ftp": ("Checking your FTP", "Checked your FTP")
        case "get_zones": ("Reading your zones", "Read your zones")
        case "get_profile": ("Reading your profile", "Read your profile")
        case "search_workouts":
            input["query"]?.stringValue.map { ("Searching workouts for \"\($0)\"", "Searched workouts for \"\($0)\"") }
                ?? ("Searching workouts", "Searched workouts")
        case "get_workout": ("Reading the workout", "Read the workout")
        case "list_routes": ("Looking at routes", "Looked at routes")
        case "replan_tired": ("Easing the next days", "Eased the next days")
        case "ride_indoors": ("Moving the ride indoors", "Moved the ride indoors")
        case "shuffle_session": ("Finding another workout", "Found another workout")
        case "swap_workout": ("Swapping the workout", "Swapped the workout")
        case "move_session": ("Moving the session", "Moved the session")
        case "skip_session": ("Skipping the session", "Skipped the session")
        case "shape_training": ("Reshaping your plan", "Reshaped your plan")
        case "schedule_workout": ("Scheduling the workout", "Scheduled the workout")
        case "open_in_zephyr": ("Opening it in Zephyr", "Opened it in Zephyr")
        case "WebSearch":
            input["query"]?.stringValue.map { ("Searching the web for \"\($0)\"", "Searched the web for \"\($0)\"") }
                ?? ("Searching the web", "Searched the web")
        case "WebFetch": ("Reading a web page", "Read a web page")
        case "Read", "Glob", "Grep": ("Reading a file", "Read a file")
        case "TodoWrite": ("Planning the steps", "Planned the steps")
        default: ("Using \(tool)", "Used \(tool)")
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    static func symbol(tool: String) -> String {
        switch tool {
        case "get_today": "sun.horizon"
        case "get_plan", "why_plan_changed": "calendar"
        case "get_session", "get_workout", "search_workouts": "figure.outdoor.cycle"
        case "list_activities", "get_activity": "bicycle"
        case "get_fitness": "chart.xyaxis.line"
        case "get_ftp", "get_zones": "bolt"
        case "get_profile": "person"
        case "list_routes": "map"
        case "replan_tired": "bed.double"
        case "ride_indoors": "house"
        case "shuffle_session", "swap_workout": "arrow.triangle.2.circlepath"
        case "move_session": "arrow.left.arrow.right"
        case "skip_session": "forward"
        case "shape_training": "slider.horizontal.3"
        case "schedule_workout": "calendar.badge.plus"
        case "open_in_zephyr": "arrow.up.forward.app"
        case "WebSearch", "WebFetch": "globe"
        case "TodoWrite": "checklist"
        default: "doc.text.magnifyingglass"
        }
    }
}
