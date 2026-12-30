// Assistant/AssistantMentionSearch.swift
// Zephyr
//
// What `@` finds: this week's and next week's sessions, the library's workouts, recent rides and the routes, best
// matches first; with no query, the sessions around today.

import Foundation
import ZephyrKit

enum AssistantMentionSearch {
    @MainActor
    static func candidates(for query: String, in app: AppSession, limit: Int = 8) -> [AssistantMention] {
        let training = app.training
        let now = training.now()
        let start = Calendar.training.startOfWeek(for: now)
        let window = start.addingTimeInterval(-7 * 86_400)..<start.addingTimeInterval(14 * 86_400)
        let sessions = training.plan.weeks.filter { window.contains($0.start) }
            .flatMap(\.sessions).sorted { abs($0.date.timeIntervalSince(now)) < abs($1.date.timeIntervalSince(now)) }
            .map { AssistantMention(link: .session(id: $0.id), title: SessionReview.name(of: $0),
                                    detail: "\(Format.relativeDay($0.date, now: now)) · \(Format.tss($0.plannedTSS))") }
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return Array(sessions.prefix(limit)) }
        let rides = training.activities.sorted { $0.startDate > $1.startDate }.prefix(60)
            .map { AssistantMention(link: .activity(id: $0.id), title: $0.name, detail: "Ride · \(Format.dayMonth($0.startDate))") }
        let workouts = WorkoutLibrary.all
            .map { AssistantMention(link: .workout(id: $0.id), title: $0.name,
                                    detail: "Workout · \(Format.minutes($0.durationMinutes(for: .indoor)))") }
        let routes = RouteLibrary.rideable
            .map { AssistantMention(link: .route(id: $0.id), title: $0.name, detail: "Route · \(Int($0.lengthM / 1000)) km") }
        let scored = (sessions + rides + workouts + routes).compactMap { mention -> (AssistantMention, Int)? in
            let title = mention.title.lowercased()
            if title.hasPrefix(needle) { return (mention, 0) }
            if title.split(separator: " ").contains(where: { $0.hasPrefix(needle) }) { return (mention, 1) }
            if title.contains(needle) || (mention.detail?.lowercased().contains(needle) ?? false) { return (mention, 2) }
            return nil
        }
        // Stable within a score, so sessions stay before rides, workouts and routes; repeated names (the same workout
        // ridden every week) show once, the most recent.
        var seen = Set<String>()
        return scored.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
            .filter { seen.insert("\($0.link.host() ?? "")/\($0.title)").inserted }.prefix(limit).map { $0 }
    }
}
