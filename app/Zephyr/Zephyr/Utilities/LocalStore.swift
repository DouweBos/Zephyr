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

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zephyr", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("zephyr.json")
    }

    func load() -> LocalSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder.zephyr.decode(LocalSnapshot.self, from: data)
    }

    func save(_ snapshot: LocalSnapshot) {
        var trimmed = snapshot
        let cutoff = Date.now.addingTimeInterval(-30 * 86_400)
        trimmed.activities = snapshot.activities.map { activity in
            guard activity.startDate < cutoff else { return activity }
            var light = activity
            light.streams = nil
            return light
        }
        guard let data = try? JSONEncoder.zephyr.encode(trimmed) else { return }
        try? data.write(to: url, options: .atomic)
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
    func save(_ snapshot: LocalSnapshot) { self.snapshot = snapshot }
}
