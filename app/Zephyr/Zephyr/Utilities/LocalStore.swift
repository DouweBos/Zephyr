// Utilities/LocalStore.swift
// Zephyr
//
// The on-device copy of everything: offline-first, synced through the Worker when signed in.

import Foundation
import ZephyrKit

/// What's saved between launches.
struct LocalSnapshot: Codable {
    var profile: AthleteProfile
    var onboarded: Bool
    var plan: TrainingPlan?
    var activities: [Activity]
    /// When each synced record last changed here, keyed `kind:id`.
    var changes: [String: Date]
    var customWorkouts: [CustomWorkout] = []

    init(profile: AthleteProfile, onboarded: Bool, plan: TrainingPlan?, activities: [Activity], changes: [String: Date],
         customWorkouts: [CustomWorkout] = []) {
        self.profile = profile
        self.onboarded = onboarded
        self.plan = plan
        self.activities = activities
        self.changes = changes
        self.customWorkouts = customWorkouts
    }

    private enum CodingKeys: String, CodingKey { case profile, onboarded, plan, activities, changes, customWorkouts }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        profile = try container.decode(AthleteProfile.self, forKey: .profile)
        onboarded = try container.decode(Bool.self, forKey: .onboarded)
        plan = try container.decodeIfPresent(TrainingPlan.self, forKey: .plan)
        activities = try container.decode([Activity].self, forKey: .activities)
        changes = try container.decode([String: Date].self, forKey: .changes)
        customWorkouts = try container.decodeIfPresent([CustomWorkout].self, forKey: .customWorkouts) ?? []
    }

    static let empty = LocalSnapshot(profile: AthleteProfile(), onboarded: false, plan: nil, activities: [], changes: [:])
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
