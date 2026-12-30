// Mocks/MockAssistantScript.swift
// Zephyr
//
// The mock's Claude: answers by keyword with scripted stream-json that calls Zephyr's real tools on the fixture rider,
// so the panel, cards, tools and Undo all run without the CLI or a network.

#if os(macOS)
import Foundation
import ZephyrKit

enum MockAssistantScript {
    typealias Line = ScriptedClaude.Line

    static let followUps = ["Show me the session", "Find an easier workout", "Why did my plan change?"]

    @MainActor
    static func lines(for prompt: String, turn: Int, app: AppSession?) -> [String] {
        guard let app else { return [Line.start(), Line.text("Zephyr isn't ready yet."), Line.done()] }
        let lower = prompt.lowercased()
        let mentioned = ZephyrLink.extract(from: prompt)
        let session = mentioned.lazy.compactMap { link -> PlannedSession? in
            if case .session(let id) = link { return app.training.session(id: id) } else { return nil }
        }.first ?? app.training.todaysSessions.first { $0.kind.isRide } ?? app.training.currentWeek?.sessions.first { $0.kind.isRide }
        let body: [String]
        if lower.contains("why") {
            body = [Line.tool("t\(turn)a", "why_plan_changed"),
                    Line.text(whyAnswer(session))]
        } else if lower.contains("another") || lower.contains("swap"), let session,
                  let category = WorkoutLibrary.template(id: session.kind.templateID)?.category,
                  let other = WorkoutLibrary.templates(in: category).first(where: { $0.id != session.kind.templateID }) {
            body = [Line.tool("t\(turn)a", "swap_workout", ["session_id": .string(session.id), "workout_id": .string(other.id)]),
                    Line.text("Done: [\(other.name)](\(ZephyrLink.session(id: session.id).url)) replaces \(SessionReview.name(of: session)), "
                              + "the same kind of work for the day. Undo puts the original back.")]
        } else if lower.contains("find") || lower.contains("workout") || lower.contains("easier") {
            let pick = WorkoutLibrary.all.first { $0.name.localizedCaseInsensitiveContains("sweet spot") } ?? WorkoutLibrary.all.first
            body = [Line.tool("t\(turn)a", "search_workouts", ["query": "sweet spot"]),
                    Line.text(pick.map { "[\($0.name)](\(ZephyrLink.workout(id: $0.id).url)) fits: steady sweet spot that builds FTP without "
                        + "the cost of VO2 work. Want me to schedule it for Thursday?" } ?? "Nothing in the library matches yet.")]
        } else if lower.contains("ride") && (lower.contains("last") || lower.contains("yesterday")),
                  let activity = app.training.activities.max(by: { $0.startDate < $1.startDate }) {
            body = [Line.tool("t\(turn)a", "list_activities", ["limit": 5]),
                    Line.text("Your last ride, [\(activity.name)](\(ZephyrLink.activity(id: activity.id).url)), sat where the plan wanted it. "
                              + "Fatigue is up a little, so tomorrow stays easy.")]
        } else if lower.contains("route") || lower.contains("climb") {
            let route = EngineRoutes.rideable.first { $0.id == "alpe-dhuez" } ?? EngineRoutes.rideable.first
            body = [Line.tool("t\(turn)a", "list_routes"),
                    Line.text(route.map { "[\($0.name)](\(ZephyrLink.route(id: $0.id).url)) suits a long climbing day: steady grade, "
                        + "good for sweet spot efforts uphill." } ?? "There are no routes yet.")]
        } else {
            body = [Line.tool("t\(turn)a", "get_today"),
                    Line.text(todayAnswer(session))]
        }
        return [Line.start()] + body + [Line.done()]
    }

    private static func todayAnswer(_ session: PlannedSession?) -> String {
        guard let session else { return "Nothing's planned today: a rest day. Keep it easy and sleep well." }
        return """
            Today is [\(SessionReview.name(of: session))](\(ZephyrLink.session(id: session.id).url)), \(session.durationMinutes) min at about \
            \(Int(session.plannedTSS)) TSS. Your readiness is good, so ride it as planned and keep the recoveries honest.
            """
    }

    private static func whyAnswer(_ session: PlannedSession?) -> String {
        guard let session, let swap = session.swap else {
            return "The planner hasn't changed this week: every session is where the block put it."
        }
        return "[\(SessionReview.name(of: session))](\(ZephyrLink.session(id: session.id).url)) changed because: \(swap.reason)."
    }
}
#endif

#if os(macOS)
/// A mock session with a finished exchange in the assistant, for previews and snapshots.
@MainActor
enum AssistantPreview {
    static func session(open: Bool = true) -> AppSession {
        let app = AppSession.preview()
        let claude = app.assistant
        claude.isPanelOpen = open
        let chat = claude.tabs.active
        let session = app.training.todaysSessions.first { $0.kind.isRide } ?? app.training.currentWeek?.sessions.first { $0.kind.isRide }
        let workout = WorkoutLibrary.all.first { $0.name.localizedCaseInsensitiveContains("sweet spot") } ?? WorkoutLibrary.all.first
        let change = claude.changes.record("Moved \(session.map(SessionReview.name(of:)) ?? "the ride") to Thursday.") {}
        typealias Line = ScriptedClaude.Line
        var lines = [Line.start(), Line.tool("a", "get_today"), Line.result("a", #"{"readiness":{"score":72}}"#)]
        if let session {
            lines.append(Line.text("""
                Today is [\(SessionReview.name(of: session))](\(ZephyrLink.session(id: session.id).url)): \(session.durationMinutes) min at about \
                \(Int(session.plannedTSS)) TSS. Readiness is 72, so it stays as planned.
                """))
        }
        if let workout {
            lines += [Line.tool("b", "search_workouts", ["query": "sweet spot"]), Line.result("b", "{}"),
                      Line.text("For Thursday, [\(workout.name)](\(ZephyrLink.workout(id: workout.id).url)) keeps the block's sweet spot work.")]
        }
        lines += [Line.tool("c", "move_session", ["session_id": .string(session?.id ?? "")]),
                  Line.result("c", #"{"done":true,"change_id":"\#(change)"}"#), Line.done()]
        chat.loadFixture(prompt: "What should I do today? Can I move it to Thursday?", lines: lines, followUps: MockAssistantScript.followUps)
        return app
    }
}
#endif
