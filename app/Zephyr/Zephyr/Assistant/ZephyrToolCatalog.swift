// Assistant/ZephyrToolCatalog.swift
// Zephyr
//
// The names, descriptions and input schemas of Zephyr's MCP tools, as Claude sees them.

import Foundation
import ZephyrKit

enum ZephyrToolCatalog {
    static let all: [MCPTool] = reads + actions

    private static func object(_ properties: [String: JSONValue], required: [String] = []) -> JSONValue {
        ["type": "object", "properties": .object(properties), "required": .array(required.map { .string($0) }), "additionalProperties": false]
    }

    private static func string(_ description: String) -> JSONValue { ["type": "string", "description": .string(description)] }
    private static func integer(_ description: String, _ range: ClosedRange<Int>) -> JSONValue {
        ["type": "integer", "minimum": .number(Double(range.lowerBound)), "maximum": .number(Double(range.upperBound)),
         "description": .string(description)]
    }

    private static let sessionID = string("A session id from get_plan or get_today.")
    private static let day = string("A day as YYYY-MM-DD, in this week of the plan.")
    private static let confirmation = string("Only when re-calling after the rider said yes: the code the first call returned.")

    static let reads: [MCPTool] = [
        MCPTool(name: "get_today", title: "Today", description: """
            Today: the date, today's planned sessions, readiness (score, level, every factor with its points, and the \
            advice), form, fitness and fatigue, and how the rider said they feel.
            """, inputSchema: object([:])),
        MCPTool(name: "get_plan", title: "Plan", description: """
            The rolling plan by week: phase (base, build, recovery), cycle, target and planned TSS, and each session \
            (id, day, name, ride or strength, indoor or outdoor, minutes, TSS, key or easy, status, the planner's note \
            and any swap or move with its reason). Link to a session as [name](zephyr://session/<id>).
            """, inputSchema: object([
                "weeks_ahead": integer("Weeks after this one, default 1.", 0...3),
                "weeks_back": integer("Finished weeks before this one, default 0.", 0...8)
            ])),
        MCPTool(name: "get_session", title: "Session", description: """
            One planned session: its workout's steps as % of FTP and in watts, time in each power zone, the planner's \
            note, any swap or move, and the ride that completed it.
            """, inputSchema: object(["session_id": sessionID], required: ["session_id"])),
        MCPTool(name: "why_plan_changed", title: "Why the plan changed", description: """
            What the last replan changed and why, and every session this week and next with a note or swap from the \
            planner (missed sessions moved, an easy day after a hard ride, a tired day, weather swaps, the rider's edits).
            """, inputSchema: object([:])),
        MCPTool(name: "list_activities", title: "Rides", description: """
            Rides and strength sessions, newest first: id, name, date, minutes, distance, elevation, TSS, normalized \
            power, intensity factor, average power and heart rate, and the planned session it completed. Link to one \
            as [name](zephyr://activity/<id>).
            """, inputSchema: object([
                "days": integer("How far back, default 28.", 1...365),
                "limit": integer("At most this many, default 30.", 1...100)
            ])),
        MCPTool(name: "get_activity", title: "Ride", description: "One ride's stats, laps and best powers (5 s to 60 min).",
                inputSchema: object(["activity_id": string("An id from list_activities.")], required: ["activity_id"])),
        MCPTool(name: "get_fitness", title: "Fitness", description: """
            Fitness (CTL), fatigue (ATL) and form (TSB) by day, from history and forecast through the planned weeks, \
            with the ramp rate and form band.
            """, inputSchema: object([
                "days_back": integer("History days, default 42.", 0...365),
                "days_ahead": integer("Forecast days, default 28.", 0...28)
            ])),
        MCPTool(name: "get_ftp", title: "FTP", description: """
            FTP: the value zones use (the rider's own or estimated), the estimate (critical power, W′, how it was \
            fitted), weekly eFTP for 16 weeks, and the predicted range in about four weeks if the plan is ridden.
            """, inputSchema: object([:])),
        MCPTool(name: "get_zones", title: "Zones", description: "Power zones in watts from FTP, and heart-rate zones in bpm.",
                inputSchema: object([:])),
        MCPTool(name: "get_profile", title: "Rider", description: """
            The rider's settings the planner uses: focus, weekly hours, minutes per weekday, smart trainer, strength \
            training (on or off; when off nothing plans or offers strength), its sessions a week and where (Gym, Home or \
            Bodyweight), weight, heart rates, whether tests are planned.
            """, inputSchema: object([:])),
        MCPTool(name: "search_workouts", title: "Search workouts", description: """
            Search the workout library and the rider's own workouts: id, name, category, minutes, TSS, summary. Link to \
            one as [name](zephyr://workout/<id>).
            """, inputSchema: object([
                "query": string("Words in the name or summary. Empty lists by category."),
                "category": ["type": "string", "enum": .array(WorkoutCategory.allCases.map { .string($0.rawValue) })],
                "max_minutes": integer("At most this long.", 10...600),
                "min_minutes": integer("At least this long.", 0...600),
                "own_only": ["type": "boolean", "description": "Only the rider's own workouts."]
            ])),
        MCPTool(name: "get_workout", title: "Workout", description: "A workout's steps as % of FTP and watts, minutes, TSS and zones.",
                inputSchema: object(["workout_id": string("An id from search_workouts.")], required: ["workout_id"])),
        MCPTool(name: "list_routes", title: "Routes", description: """
            Zephyr Ride's routes, classic climbs and the rider's imported routes: id, name, style, km, climbing. Link to \
            one as [name](zephyr://route/<id>).
            """, inputSchema: object(["style": ["type": "string", "enum": .array(RouteStyle.allCases.map { .string($0.rawValue) })]]))
    ]

    static let actions: [MCPTool] = [
        MCPTool(name: "replan_tired", title: "Ease the next days", description: """
            The rider is tired: today's hard session becomes an easy spin and moves later if it can, as Training › Ease \
            the Next Days does. Needs the rider's yes first.
            """, inputSchema: object(["confirmation": confirmation]), isDestructive: true),
        MCPTool(name: "ride_indoors", title: "Ride indoors", description: "Put a planned outdoor ride on the trainer, in ERG.",
                inputSchema: object(["session_id": sessionID], required: ["session_id"]), isDestructive: true),
        MCPTool(name: "shuffle_session", title: "Another workout", description: "Swap a planned ride for another one like it that fits the day.",
                inputSchema: object(["session_id": sessionID], required: ["session_id"]), isDestructive: true),
        MCPTool(name: "swap_workout", title: "Swap workout", description: """
            Put a library workout or one of the rider's own in a planned session's place. Returns the planner's \
            warnings (hard days back to back, a recovery week, longer than the day); tell the rider about them.
            """, inputSchema: object([
                "session_id": sessionID, "workout_id": string("A workout id from search_workouts.")
            ], required: ["session_id", "workout_id"]), isDestructive: true),
        MCPTool(name: "move_session", title: "Move session", description: """
            Move a planned session to another day this week, trading places with what's planned there. The planner \
            refuses a hard session next to another hard day, or a day without the time.
            """, inputSchema: object([
                "session_id": sessionID, "day": day, "reason": string("Why, in the rider's words, shown on the session.")
            ], required: ["session_id", "day"]), isDestructive: true),
        MCPTool(name: "skip_session", title: "Skip session", description: """
            Skip a planned session: it stays in the week, marked skipped, and its load leaves the week. Needs the \
            rider's yes first.
            """, inputSchema: object([
                "session_id": sessionID, "reason": string("Why, shown on the session."), "confirmation": confirmation
            ], required: ["session_id"]), isDestructive: true),
        MCPTool(name: "schedule_workout", title: "Schedule workout", description: """
            Put a workout on a day this week: in place of that day's planned ride, or as a new session on a day \
            without one. Returns the planner's warnings.
            """, inputSchema: object(["workout_id": string("A workout id from search_workouts."), "day": day],
                                     required: ["workout_id", "day"]), isDestructive: true),
        MCPTool(name: "shape_training", title: "Shape your training", description: """
            Set "Shape your training"'s nudges, which re-plan from today within the planner's safety rules: more or \
            less of a kind of training (amount -2...2, strength -2...1) and easier or harder (intensity -2...2, not for \
            endurance or strength). The nudges given replace the current ones; clear returns the plan to its focus. \
            get_profile shows the current nudges. Needs the rider's yes first.
            """, inputSchema: object([
                "nudges": ["type": "array", "items": object([
                    "focus": ["type": "string", "enum": .array(NudgeFocus.allCases.map { .string($0.rawValue) })],
                    "amount": integer("More (+) or less (-) of it.", -2...2),
                    "intensity": integer("Harder (+) or easier (-).", -2...2)
                ], required: ["focus"])],
                "for_this_block": ["type": "boolean", "description": "Until the current four-week block ends; otherwise until changed."],
                "clear": ["type": "boolean", "description": "Remove every nudge."],
                "confirmation": confirmation
            ]), isDestructive: true),
        MCPTool(name: "open_in_zephyr", title: "Open in Zephyr", description: """
            Show something in Zephyr beside the chat: a zephyr:// link (session, workout, activity, route) or a screen \
            (\(ZephyrLink.screens.joined(separator: ", "))).
            """, inputSchema: object(["link": string("A zephyr:// link, or zephyr://screen/<name>.")], required: ["link"]))
    ]
}
