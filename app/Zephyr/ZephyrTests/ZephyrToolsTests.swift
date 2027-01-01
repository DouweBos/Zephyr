import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Zephyr's MCP tools against the mock rider: every read answers, and changes go through `AppSession.handle(_:)`, ask
/// for the rider's yes when destructive, and undo.
@MainActor
struct ZephyrToolsTests {
    private func tools() -> (AppSession, ZephyrTools) {
        let app = AppSession.mock()
        return (app, ZephyrTools(app: app, changes: app.assistant.changes))
    }

    @Test func everyReadAnswersFromTheRidersStores() async throws {
        let (app, tools) = tools()
        #expect(Set(tools.tools.map(\.name)).count == tools.tools.count)
        let session = try #require(app.training.currentWeek?.sessions.first { $0.kind.isRide })
        let activity = try #require(app.training.activities.last)
        let workout = try #require(WorkoutLibrary.all.first)
        let calls: [(String, JSONValue)] = [
            ("get_today", [:]), ("get_plan", ["weeks_ahead": 1]), ("get_session", ["session_id": .string(session.id)]),
            ("why_plan_changed", [:]), ("list_activities", [:]), ("get_activity", ["activity_id": .string(activity.id)]),
            ("get_fitness", [:]), ("get_ftp", [:]), ("get_zones", [:]), ("get_profile", [:]),
            ("search_workouts", ["query": "sweet spot"]), ("get_workout", ["workout_id": .string(workout.id)]), ("list_routes", [:])
        ]
        for (name, args) in calls {
            let result = await tools.call(tool: name, arguments: args)
            #expect(!result.isError, "\(name): \(result.text)")
            #expect((try? JSONValue.parse(result.text)) != nil, "\(name) answers JSON")
        }
        let plan = try JSONValue.parse(await tools.call(tool: "get_plan", arguments: [:]).text)
        #expect(plan.encoded().contains(session.id))
        #expect(await tools.call(tool: "get_session", arguments: ["session_id": "nope"]).isError)
    }

    @Test func skippingWaitsForTheRidersYesThenUndoes() async throws {
        let (app, tools) = tools()
        let session = try #require(app.training.currentWeek?.sessions.first {
            $0.status == .planned && $0.date >= Calendar.training.startOfDay(for: app.training.now())
        })
        let args: JSONValue = ["session_id": .string(session.id), "reason": "Away"]
        let ask = await tools.call(tool: "skip_session", arguments: args)
        #expect(ask.text.hasPrefix("Not done yet"))
        #expect(app.training.session(id: session.id)?.status == .planned)
        let code = try #require(ask.text.split(separator: "\"").last { $0.count == 8 }.map(String.init))
        var confirmed = args.objectValue ?? [:]
        confirmed["confirmation"] = .string(code)
        // Claude can't confirm its own question in the same turn.
        #expect(await tools.call(tool: "skip_session", arguments: .object(confirmed)).text.hasPrefix("Not done"))
        app.assistant.changes.noteUserMessage()
        let done = try JSONValue.parse(await tools.call(tool: "skip_session", arguments: .object(confirmed)).text)
        #expect(app.training.session(id: session.id)?.status == .skipped)
        try await app.assistant.changes.undo(id: try #require(done["change_id"]?.stringValue))
        #expect(app.training.session(id: session.id)?.status == .planned)
    }

    @Test func shapingTrainingWaitsForTheRidersYesThenReshapesAndUndoes() async throws {
        let (app, tools) = tools()
        #expect(app.training.profile.trainingBias == nil)
        let args: JSONValue = ["nudges": [["focus": "threshold", "amount": 1]], "for_this_block": true]
        let ask = await tools.call(tool: "shape_training", arguments: args)
        #expect(ask.text.hasPrefix("Not done yet") && ask.text.contains("threshold"))
        #expect(app.training.profile.trainingBias == nil)
        let code = try #require(ask.text.split(separator: "\"").last { $0.count == 8 }.map(String.init))
        var confirmed = args.objectValue ?? [:]
        confirmed["confirmation"] = .string(code)
        app.assistant.changes.noteUserMessage()
        let done = try JSONValue.parse(await tools.call(tool: "shape_training", arguments: .object(confirmed)).text)
        #expect(app.training.profile.trainingBias?.amount(.threshold) == 1)
        #expect(app.training.profile.trainingBias?.nudges[.threshold]?.until != nil)
        #expect(app.shaping.draft.amount(.threshold) == 1)
        let profile = try JSONValue.parse(await tools.call(tool: "get_profile", arguments: [:]).text)
        #expect(profile["nudges"]?.stringValue != nil)
        #expect(profile["strength_training"]?.boolValue == true && profile["strength_where"]?.stringValue == app.training.profile.equipment.title)
        try await app.assistant.changes.undo(id: try #require(done["change_id"]?.stringValue))
        #expect(app.training.profile.trainingBias == nil)
        #expect(await tools.call(tool: "shape_training", arguments: ["nudges": [["focus": "nope"]]]).isError)
    }

    @Test func signedOutThereIsNothingToReadAndOpeningGoesThroughTheSession() async {
        let (app, tools) = tools()
        let opened = await tools.call(tool: "open_in_zephyr", arguments: ["link": "zephyr://screen/progress"])
        #expect(!opened.isError && app.selectedTab == .progress)
        #expect(app.toast == nil)
        #expect(await tools.call(tool: "open_in_zephyr", arguments: ["link": "https://example.com"]).isError)

        let signedOut = AppSession.mock(signedIn: false)
        let none = await ZephyrTools(app: signedOut, changes: AssistantChangeLog()).call(tool: "get_today", arguments: [:])
        #expect(none.isError)
    }
}
