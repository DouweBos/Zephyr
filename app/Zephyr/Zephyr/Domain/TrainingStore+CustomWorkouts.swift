// Domain/TrainingStore+CustomWorkouts.swift
// Zephyr
//
// The rider's own workouts: saved on the backend and swapped in for planned sessions.

import Foundation
import ZephyrKit

extension TrainingStore: WorkoutPreviewing {
    func previewWorkout(name: String, blocks: [WorkoutBlock]) async -> WorkoutPreview? {
        guard let api, canAsk() else { return nil }
        return try? await api.previewWorkout(name: name, blocks: blocks)
    }

    func previewWorkout(name: String, notation: String) async -> WorkoutPreview? {
        guard let api, canAsk() else { return nil }
        return try? await api.previewWorkout(name: name, notation: notation)
    }

    func customWorkout(id: String) -> CustomWorkout? { customWorkouts.first { $0.id == id } }

    var customTemplates: [WorkoutTemplate] { customWorkouts.compactMap(\.template) }

    /// Saves a new or edited workout through the backend, which checks it rides and rescores the sessions it's swapped into.
    func saveCustomWorkout(_ workout: CustomWorkout) async {
        guard let api, canAsk() else {
            onNotice?(Self.needsConnection)
            return
        }
        do {
            let saved = try await api.putCustomWorkout(workout)
            WorkoutLibrary.register([saved])
            await refresh()
        } catch {
            onNotice?(error.localizedDescription)
        }
    }

    /// Deletes it everywhere; the backend puts the sessions it was swapped into back to the plan's.
    func deleteCustomWorkout(id: String) async {
        guard let api, canAsk() else {
            onNotice?(Self.needsConnection)
            return
        }
        do {
            try await api.deleteCustomWorkout(id: id)
            WorkoutLibrary.unregister(id: id)
            await refresh()
        } catch {
            onNotice?(error.localizedDescription)
        }
    }

    /// Sends a workout file (Zwift, ERG, MRC or FIT) to the backend for the import preview, read against the rider's FTP
    /// and heart rates there. Nothing is saved until the preview's Save.
    func importWorkout(from url: URL) async throws -> WorkoutImport {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw WorkoutFileError.unreadable(fileName: url.lastPathComponent)
        }
        guard let api, canAsk() else { throw WorkoutFileError.offline }
        do {
            return try await api.importWorkout(data, fileName: url.lastPathComponent)
        } catch APIError.refused(let reason) {
            throw WorkoutFileError.refused(reason)
        }
    }

    /// What the swap would change, from the backend; nil offline.
    func swapPreview(_ template: WorkoutTemplate, for session: PlannedSession) async -> CustomSwapPreview? {
        guard let api, canAsk() else { return nil }
        return try? await api.previewSwap(sessionID: session.id, workoutID: template.id)
    }

    func swap(_ session: PlannedSession, for template: WorkoutTemplate) async -> PlanOpAnswer.Applied? {
        await ask(.swapWorkout(sessionID: session.id, workoutID: template.id))
    }
}

enum WorkoutFileError: LocalizedError, Equatable {
    case unreadable(fileName: String)
    case refused(String)
    case offline

    var errorDescription: String? {
        switch self {
        case .unreadable(let file): "Zephyr couldn't open “\(file)”. Check it's downloaded and try again."
        case .refused(let reason): reason
        case .offline: TrainingStore.needsConnection
        }
    }
}
