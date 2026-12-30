// Domain/AppSession+WorkoutFiles.swift
// Zephyr
//
// Workout files opened with Zephyr from Finder or Files, or shared to it from another app: the import preview opens
// over whatever screen is showing.

import Foundation
import ZephyrKit

extension AppSession {
    /// The backend reads the file into the import preview, or says why it can't; signed out it asks to sign in, as Import
    /// workout does.
    func openWorkoutFile(_ url: URL) async {
        defer { removeInboxCopy(url) }
        guard isSignedIn else { return showsSignIn = true }
        do {
            openedWorkoutFile = WorkoutImportModel(try await training.importWorkout(from: url))
        } catch {
            show(error.localizedDescription)
        }
    }

    func closeWorkoutFile() { openedWorkoutFile = nil }

    /// iOS copies a file shared to Zephyr into Documents/Inbox; once read it's no longer needed there.
    private func removeInboxCopy(_ url: URL) {
        guard url.deletingLastPathComponent().lastPathComponent == "Inbox",
              url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "Documents" else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
