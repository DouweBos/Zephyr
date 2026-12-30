// Domain/TrainingStore+CustomWorkouts.swift
// Zephyr
//
// The rider's own workouts: saved on the backend and swapped in for planned sessions.

import Foundation
import ZephyrKit

extension TrainingStore {
    func customWorkout(id: String) -> CustomWorkout? { customWorkouts.first { $0.id == id } }

    var customTemplates: [WorkoutTemplate] { customWorkouts.compactMap(\.template) }

    /// Saves a new or edited workout through the backend, which checks it rides; sessions it's swapped into take its new load.
    func saveCustomWorkout(_ workout: CustomWorkout) async {
        guard let api, canAsk() else {
            onNotice?(Self.needsConnection)
            return
        }
        do {
            let saved = try await api.putCustomWorkout(workout)
            WorkoutLibrary.register([saved])
            await refresh()
            await rescoreSwaps(using: saved)
        } catch {
            onNotice?(error.localizedDescription)
        }
    }

    /// Deletes it everywhere; sessions it was swapped into go back to the plan's.
    func deleteCustomWorkout(id: String) async {
        guard let api, canAsk() else {
            onNotice?(Self.needsConnection)
            return
        }
        for session in plan.weeks.flatMap(\.sessions) where session.kind.templateID == id && session.status == .planned {
            await revertSwap(session: session)
        }
        do {
            try await api.deleteCustomWorkout(id: id)
            WorkoutLibrary.unregister(id: id)
            await refresh()
        } catch {
            onNotice?(error.localizedDescription)
        }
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

    /// What the swap would change, from the backend; nil offline.
    func swapPreview(_ template: WorkoutTemplate, for session: PlannedSession) async -> CustomSwapPreview? {
        guard let api, canAsk() else { return nil }
        return try? await api.previewSwap(sessionID: session.id, workoutID: template.id)
    }

    func swap(_ session: PlannedSession, for template: WorkoutTemplate) async -> PlanOpAnswer.Applied? {
        await ask(.swapWorkout(sessionID: session.id, workoutID: template.id))
    }

    private func rescoreSwaps(using workout: CustomWorkout) async {
        guard let template = workout.template else { return }
        let uses = { (session: PlannedSession) in session.kind.templateID == workout.id && session.status == .planned }
        let weeks = plan.weeks.filter { $0.sessions.contains(where: uses) }.map { week in
            var week = week
            for index in week.sessions.indices where uses(week.sessions[index]) {
                let variant = week.sessions[index].kind.variant ?? .indoor
                week.sessions[index].plannedTSS = template.tss(for: variant)
                week.sessions[index].durationMinutes = template.durationMinutes(for: variant)
                week.sessions[index].isKey = template.category.isKey
            }
            return week
        }
        await restore(weeks)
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
