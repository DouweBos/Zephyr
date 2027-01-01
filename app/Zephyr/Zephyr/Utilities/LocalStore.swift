// Utilities/LocalStore.swift
// Zephyr
//
// The on-device cache of the backend's answers: Zephyr opens and rides offline, and plans when it can ask.

import Foundation
import ZephyrKit

/// The backend's latest answers for this rider, kept so Zephyr opens and rides offline, and what waits to go up.
struct LocalSnapshot: Codable {
    var profile: AthleteProfile
    var onboarded: Bool
    var plan: TrainingPlan?
    var revision: Int = 0
    /// What the planner allows on each planned session, by id, as the plan's answer said.
    var actions: [String: SessionActions]?
    var activities: [Activity]
    var customWorkouts: [CustomWorkout] = []
    var today: TodayAnswer?
    /// When the backend last answered.
    var refreshedAt: Date?
    /// Rides, strength logs and check-ins made offline, sent in order once the backend is reachable.
    var pending: [PendingWrite] = []
    /// Progress and achievements as the backend last computed them, shown offline with their age.
    var progress: ProgressAnswer?
    var progression: Progression?
    /// Last sets and next targets by exercise, so a strength session starts offline with them.
    var strength: StrengthAnswer?
    /// The backend's changes cursor at the last refresh.
    var changesCursor: Int?
    /// Zephyr Ride's calendar by local day (`YYYY-MM-DD`), today's and tomorrow's as the server last answered.
    var events: [String: EventsAnswer]?

    init(profile: AthleteProfile, onboarded: Bool, plan: TrainingPlan?, revision: Int = 0, actions: [String: SessionActions]? = nil,
         activities: [Activity],
         customWorkouts: [CustomWorkout] = [], today: TodayAnswer? = nil, refreshedAt: Date? = nil, pending: [PendingWrite] = [],
         progress: ProgressAnswer? = nil, progression: Progression? = nil, changesCursor: Int? = nil,
         events: [String: EventsAnswer]? = nil, strength: StrengthAnswer? = nil) {
        self.strength = strength
        self.profile = profile
        self.onboarded = onboarded
        self.plan = plan
        self.revision = revision
        self.actions = actions
        self.activities = activities
        self.customWorkouts = customWorkouts
        self.today = today
        self.refreshedAt = refreshedAt
        self.pending = pending
        self.progress = progress
        self.progression = progression
        self.changesCursor = changesCursor
        self.events = events
    }

    static let empty = LocalSnapshot(profile: AthleteProfile(), onboarded: false, plan: nil, activities: [])
}

/// A write that doesn't need an answer to be useful at once, so it can wait for a connection.
enum PendingWrite: Codable, Hashable {
    case activity(Activity)
    case strength(StrengthLog, sessionID: String?)
    case checkIn(day: Date, feeling: Feeling?, soreness: Soreness?)
    case health([HealthDay])
    case clearHealth
}

@MainActor
protocol LocalStoring: AnyObject {
    func load() -> LocalSnapshot?
    func save(_ snapshot: LocalSnapshot)
}

/// JSON in Application Support/Zephyr. Streams older than a month are dropped: their mean-max is kept.
@MainActor
final class FileLocalStore: LocalStoring {
    private let url: URL
    /// Set when the file exists but couldn't be read (e.g. still protected), so a save never replaces it with less.
    private var unreadable = false

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zephyr", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("zephyr.json")
    }

    func load() -> LocalSnapshot? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder.zephyr.decode(LocalSnapshot.self, from: data) else {
            unreadable = true
            return nil
        }
        unreadable = false
        return snapshot
    }

    // Not .completeFileProtection: rides finish with the phone locked, and that class can't be written then.
    // The Mac relies on FileVault; there a protected file can't be read back.
    #if os(iOS)
    private static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUnlessOpen]
    #else
    private static let writeOptions: Data.WritingOptions = [.atomic]
    #endif

    func save(_ snapshot: LocalSnapshot) {
        guard !unreadable else { return }
        var trimmed = snapshot
        let cutoff = Date.now.addingTimeInterval(-30 * 86_400)
        trimmed.activities = snapshot.activities.map { activity in
            guard activity.startDate < cutoff else { return activity }
            var light = activity
            light.streams = nil
            return light
        }
        guard let data = try? JSONEncoder.zephyr.encode(trimmed) else { return }
        try? data.write(to: url, options: Self.writeOptions)
    }
}

/// For previews, tests and `-ZephyrMock`: nothing touches disk.
@MainActor
final class MemoryLocalStore: LocalStoring {
    private var snapshot: LocalSnapshot?

    init(_ snapshot: LocalSnapshot? = nil) {
        self.snapshot = snapshot
    }

    func load() -> LocalSnapshot? { snapshot }
    // Not .completeFileProtection: rides finish with the phone locked, and that class can't be written then.
    // The Mac relies on FileVault; there a protected file can't be read back.
    #if os(iOS)
    private static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUnlessOpen]
    #else
    private static let writeOptions: Data.WritingOptions = [.atomic]
    #endif

    func save(_ snapshot: LocalSnapshot) { self.snapshot = snapshot }
}
