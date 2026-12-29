// Domain/TrainingStore+CustomWorkouts.swift
// Zephyr
//
// The rider's own workouts: saved and synced like the plan, and swapped in for planned sessions.

import Foundation
import ZephyrKit

extension TrainingStore {
    func customWorkout(id: String) -> CustomWorkout? { customWorkouts.first { $0.id == id } }

    var customTemplates: [WorkoutTemplate] { customWorkouts.compactMap(\.template) }

    /// Saves a new or edited workout; planned sessions it was swapped into take its new load and length.
    func saveCustomWorkout(_ workout: CustomWorkout) {
        var workout = workout
        workout.updatedAt = now()
        customWorkouts.removeAll { $0.id == workout.id }
        customWorkouts.insert(workout, at: 0)
        WorkoutLibrary.register([workout])
        markChanged("customWorkout", workout.id)
        refreshSwaps(using: workout)
        persist()
    }

    /// Deletes it here and, through its tombstone, everywhere; sessions it was swapped into go back to the plan's.
    func deleteCustomWorkout(id: String) {
        for week in plan.weeks {
            for session in week.sessions where session.kind.templateID == id && session.status == .planned {
                revertSwap(session: session)
            }
        }
        customWorkouts.removeAll { $0.id == id }
        WorkoutLibrary.unregister(id: id)
        markChanged("customWorkout", id)
        persist()
    }

    /// Reads a workout file (Zwift, ERG, MRC or FIT) for the import preview; watts and heart rates are read against the
    /// rider's FTP and heart rates. Nothing is saved until the preview's Save.
    func importWorkout(from url: URL) throws -> WorkoutImport {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw WorkoutFileError.unreadable(fileName: url.lastPathComponent)
        }
        return try WorkoutImporter.read(data, fileName: url.lastPathComponent, context: WorkoutImportContext(profile: profile, ftp: ftp))
    }

    func swapPreview(_ template: WorkoutTemplate, for session: PlannedSession) -> CustomSwapPreview? {
        guard let week = week(containing: session) else { return nil }
        return CustomSwap.preview(template, for: session, in: week, profile: profile)
    }

    func swap(_ session: PlannedSession, for template: WorkoutTemplate) {
        guard session.status == .planned, let week = week(containing: session) else { return }
        update(CustomSwap.apply(template, to: session.id, in: week, profile: profile, now: now()))
    }

    /// Pulled from another device: newer copies replace these, tombstones remove them.
    func takeCustomWorkouts(_ incoming: [CustomWorkout], removing removed: Set<String>) {
        customWorkouts.removeAll { workout in removed.contains(workout.id) || incoming.contains { $0.id == workout.id } }
        customWorkouts = (incoming + customWorkouts).sorted { $0.updatedAt > $1.updatedAt }
        WorkoutLibrary.register(incoming)
        removed.forEach { WorkoutLibrary.unregister(id: $0) }
    }

    private func refreshSwaps(using workout: CustomWorkout) {
        guard let template = workout.template else { return }
        for week in plan.weeks where week.sessions.contains(where: { $0.kind.templateID == workout.id && $0.status == .planned }) {
            var week = week
            for index in week.sessions.indices where week.sessions[index].kind.templateID == workout.id
                && week.sessions[index].status == .planned {
                let variant = week.sessions[index].kind.variant ?? .indoor
                week.sessions[index].plannedTSS = template.tss(for: variant)
                week.sessions[index].durationMinutes = template.durationMinutes(for: variant)
                week.sessions[index].isKey = template.category.isKey
            }
            update(week)
        }
    }
}

enum WorkoutFileError: LocalizedError {
    case unreadable(fileName: String)

    var errorDescription: String? {
        switch self {
        case .unreadable(let file): "Zephyr couldn't open “\(file)”. Check it's downloaded and try again."
        }
    }
}
