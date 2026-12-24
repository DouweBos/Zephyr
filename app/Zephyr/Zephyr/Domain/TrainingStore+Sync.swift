// Domain/TrainingStore+Sync.swift
// Zephyr
//
// The training store as sync sees it: settings, the plan, workouts and strength logs as records.

import Foundation
import ZephyrKit

extension TrainingStore: SyncStore {
    func records(changedSince date: Date) -> [SyncRecord] {
        changes.filter { $0.value > date }.compactMap { key, changed in
            let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            switch parts[0] {
            case "settings":
                return try? SyncRecord(kind: .settings, id: "settings", updatedAt: changed, payload: JSONValue(encoding: profile))
            case "plan":
                return try? SyncRecord(kind: .plan, id: plan.id, updatedAt: changed, payload: JSONValue(encoding: plan))
            case "workout":
                guard let activity = activities.first(where: { $0.id == parts[1] }) else {
                    return SyncRecord(kind: .workout, id: parts[1], updatedAt: changed, deleted: true, payload: .null)
                }
                var light = activity
                // Streams go to R2 as FIT; the record only carries the summary.
                light.streams = nil
                if let log = activity.strength {
                    return try? SyncRecord(kind: .strength, id: log.id, updatedAt: changed, payload: JSONValue(encoding: light))
                }
                return try? SyncRecord(kind: .workout, id: activity.id, updatedAt: changed, payload: JSONValue(encoding: light))
            default:
                return nil
            }
        }
    }

    func apply(_ records: [SyncRecord]) {
        var profile: AthleteProfile?
        var plan: TrainingPlan?
        var incoming: [Activity] = []
        for record in records {
            let changed = Date(timeIntervalSince1970: record.updatedAt / 1000)
            switch record.kind {
            case .settings:
                guard changed > (changes["settings:settings"] ?? .distantPast) else { continue }
                profile = try? record.payload.decode(AthleteProfile.self)
            case .plan:
                guard changed > (changes["plan:\(record.id)"] ?? .distantPast) else { continue }
                plan = try? record.payload.decode(TrainingPlan.self)
            case .workout, .strength:
                guard !record.deleted, let activity = try? record.payload.decode(Activity.self) else { continue }
                incoming.append(activity)
            }
        }
        replace(profile: profile, plan: plan, onboarded: profile != nil ? true : nil)
        if !incoming.isEmpty { addActivities(incoming) }
    }
}
