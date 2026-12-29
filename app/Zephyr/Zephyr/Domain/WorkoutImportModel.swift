// Domain/WorkoutImportModel.swift
// Zephyr
//
// A workout file read for its preview: what it parsed to, with the name and notes the rider can change before saving.

import Foundation
import Observation
import UniformTypeIdentifiers
import ZephyrKit

@MainActor
@Observable
final class WorkoutImportModel: Identifiable {
    let id = CustomWorkout.idPrefix + UUID().uuidString.lowercased()
    let imported: WorkoutImport
    private(set) var name: String
    private(set) var notes: String

    init(_ imported: WorkoutImport) {
        self.imported = imported
        name = imported.name
        notes = imported.description
    }

    var workout: CustomWorkout { imported.customWorkout(id: id, name: name, notes: notes) }
    var template: WorkoutTemplate? { workout.template }
    var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && template != nil }

    func rename(_ name: String) { self.name = name }
    func setNotes(_ notes: String) { self.notes = notes }
}

extension UTType {
    static let zwiftWorkout = UTType(importedAs: "dev.houwert.zephyr.zwo", conformingTo: .xml)
    static let ergWorkout = UTType(importedAs: "dev.houwert.zephyr.erg", conformingTo: .plainText)
    static let mrcWorkout = UTType(importedAs: "dev.houwert.zephyr.mrc", conformingTo: .plainText)
    static let fitFile = UTType(importedAs: "dev.houwert.zephyr.fit", conformingTo: .data)

    /// What the workout importer offers; Info.plist declares each by its extension.
    static let workoutFiles: [UTType] = [.zwiftWorkout, .ergWorkout, .mrcWorkout, .fitFile]
}
