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
            case "customWorkout":
                guard let workout = customWorkouts.first(where: { $0.id == parts[1] }) else {
                    return SyncRecord(kind: .customWorkout, id: parts[1], updatedAt: changed, deleted: true, payload: .null)
                }
                return try? SyncRecord(kind: .customWorkout, id: workout.id, updatedAt: changed, payload: JSONValue(encoding: workout))
            case "workout", "strength":
                let kind: SyncRecord.Kind = parts[0] == "strength" ? .strength : .workout
                guard let activity = activities.first(where: { $0.id == parts[1] }) else {
                    return SyncRecord(kind: kind, id: parts[1], updatedAt: changed, deleted: true, payload: .null)
                }
                var light = activity
                // Streams go to R2 as FIT; the record only carries the summary.
                light.streams = nil
                return try? SyncRecord(kind: kind, id: activity.id, updatedAt: changed, payload: JSONValue(encoding: light))
            default:
                return nil
            }
        }
    }

    func apply(_ records: [SyncRecord]) {
        applyingRemote = true
        defer { applyingRemote = false }
        var pulled = Pulled()
        for record in records { take(record, into: &pulled) }
        // A remote edit newer than a local tombstone brings the activity back.
        for activity in pulled.incoming { changes["\(Self.changeKind(activity)):\(activity.id)"] = nil }
        replace(profile: pulled.profile, plan: pulled.plan, activities: activities.filter { !pulled.removed.contains($0.id) },
                onboarded: pulled.profile.map { _ in true })
        if !pulled.incoming.isEmpty { addActivities(pulled.incoming) }
        if !pulled.customs.isEmpty || !pulled.removedCustoms.isEmpty {
            takeCustomWorkouts(pulled.customs, removing: pulled.removedCustoms)
        }
        // Stamped with the record's own time, so the next push doesn't echo it back.
        changes.merge(pulled.stamps) { _, remote in remote }
        if !pulled.removed.isEmpty { refreshPlan() } else { persist() }
    }

    var planOnThisDevice: TrainingPlan? { onboarded ? plan : nil }

    func keepPlan(fromThisDevice: Bool) {
        if fromThisDevice {
            markChanged("plan", plan.id)
            markChanged("settings", "settings")
        } else {
            changes = changes.filter { !$0.key.hasPrefix("plan:") && $0.key != "settings:settings" }
        }
        persist()
    }

    /// What a pull changes: only records newer than this device's own change to them.
    private struct Pulled {
        var profile: AthleteProfile?
        var plan: TrainingPlan?
        var incoming: [Activity] = []
        var removed: Set<String> = []
        var customs: [CustomWorkout] = []
        var removedCustoms: Set<String> = []
        var stamps: [String: Date] = [:]
    }

    private func take(_ record: SyncRecord, into pulled: inout Pulled) {
        let changed = Date(timeIntervalSince1970: record.updatedAt / 1000)
        let key = record.kind == .settings ? "settings:settings" : "\(record.kind.rawValue):\(record.id)"
        guard changed > (changes[key] ?? .distantPast) else { return }
        switch record.kind {
        case .settings:
            pulled.profile = try? record.payload.decode(AthleteProfile.self)
        case .plan:
            pulled.plan = try? record.payload.decode(TrainingPlan.self)
        case .customWorkout:
            if record.deleted {
                pulled.removedCustoms.insert(record.id)
            } else if let workout = try? record.payload.decode(CustomWorkout.self) {
                pulled.customs.append(workout)
            } else {
                return
            }
            pulled.stamps[key] = changed
        case .workout, .strength:
            if record.deleted {
                pulled.removed.insert(record.id)
            } else if let activity = try? record.payload.decode(Activity.self) {
                pulled.incoming.append(activity)
            } else {
                return
            }
            pulled.stamps[key] = changed
        }
    }
}
