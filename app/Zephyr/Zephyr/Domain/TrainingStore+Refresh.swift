// Domain/TrainingStore+Refresh.swift
// Zephyr
//
// What a refresh fetches: everything the first time, then only the caches the backend's changes cursor says are stale.

import Foundation
import ZephyrKit

/// The caches a refresh can fetch; Today is always asked, since it moves with the day and the weather.
struct StaleParts: OptionSet {
    let rawValue: Int
    static let profile = StaleParts(rawValue: 1 << 0)
    static let plan = StaleParts(rawValue: 1 << 1)
    static let activities = StaleParts(rawValue: 1 << 2)
    static let workouts = StaleParts(rawValue: 1 << 3)
    /// Progress and achievements together: both follow the history, the plan and the day.
    static let progress = StaleParts(rawValue: 1 << 4)
    static let all: StaleParts = [.profile, .plan, .activities, .workouts, .progress]
    /// Only for ordering loads: Today is always fetched.
    static let today = StaleParts(rawValue: 1 << 5)

    /// What one change on the backend makes stale here.
    init(_ kind: ChangesAnswer.Change.Kind) {
        switch kind {
        // A plan revision may carry a settings op, and moves the forecast and the streak.
        case .plan: self = [.plan, .profile, .progress]
        // The plan's session actions follow the profile (a trainer, the days free).
        case .profile: self = [.profile, .plan, .progress]
        case .checkin, .health: self = [.profile, .progress]
        case .activity: self = [.activities, .progress]
        case .workout: self = [.workouts]
        case .progress: self = [.progress]
        // The delivery settings are the Connections store's, refreshed with the providers' statuses.
        case .delivery: self = []
        }
    }

    init(rawValue: Int) { self.rawValue = rawValue }
}

extension TrainingStore {
    /// What to fetch, and the cursor to keep once it's loaded. Everything when there's no cursor yet, the page was full,
    /// or nothing has been loaded; progress and the plan too once the day has turned.
    func staleParts(_ api: ZephyrAPI) async throws -> (StaleParts, Int) {
        guard let cursor = changesCursor, refreshedAt != nil else {
            return (.all, try await api.changes(since: nil).cursor)
        }
        let answer = try await api.changes(since: cursor)
        guard answer.changes.count < ZephyrAPI.changesPage else {
            return (.all, try await api.changes(since: nil).cursor)
        }
        var parts = answer.changes.reduce(into: StaleParts()) { $0.formUnion(StaleParts($1.kind)) }
        // A new day moves fitness and streaks, and the days a session can move to.
        if let refreshedAt, !Calendar.training.isDate(refreshedAt, inSameDayAs: now()) { parts.formUnion([.progress, .plan]) }
        return (parts, answer.cursor)
    }

    /// Fetches `parts` and Today side by side; one failure fails the lot, so the caches stay as one answer. A load that
    /// lands after a later one (a ride's refresh behind a settings op's) leaves the newer answers in place.
    func load(_ parts: StaleParts, from api: ZephyrAPI) async throws {
        let ticket = issueLoadTicket()
        async let profile = parts.contains(.profile) ? api.profile() : nil
        async let plan = parts.contains(.plan) ? api.plan() : nil
        async let history = parts.contains(.activities) ? api.activities() : nil
        async let workouts = parts.contains(.workouts) ? api.customWorkouts() : nil
        async let progress = parts.contains(.progress) ? api.progress() : nil
        async let achievements = parts.contains(.progress) ? api.achievements() : nil
        async let strength = parts.contains(.progress) ? api.strength() : nil
        async let today = api.today()
        async let events = fetchEventDays(api)
        if let answer = try await profile, landed(.profile, ticket) { take(answer) }
        if let answer = try await plan, landed(.plan, ticket) { take(answer) }
        if let list = try await history, landed(.activities, ticket) { takeActivities(list) }
        if let list = try await workouts, landed(.workouts, ticket) { takeCustomWorkouts(list) }
        if let answer = try await progress, landed(.progress, ticket) { take(answer) }
        if let answer = try await achievements { take(answer) }
        if let answer = try await strength { take(answer) }
        let day = try await today
        if landed(.today, ticket) { take(day) }
        takeEventDays(try await events)
    }
}
