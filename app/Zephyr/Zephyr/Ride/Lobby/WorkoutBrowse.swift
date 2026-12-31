// Ride/Lobby/WorkoutBrowse.swift
// Zephyr
//
// The lobby's workout catalog by time and by type: four lengths on the trainer and seven kinds of session, picked as
// tiles, either or both narrowing the list.

import Foundation
import ZephyrKit

/// A workout's length on the trainer.
enum WorkoutLength: String, CaseIterable, Identifiable {
    case under30, to60, to90, over90

    var id: Self { self }

    var title: String {
        switch self {
        case .under30: "Under 30 min"
        case .to60: "30–60 min"
        case .to90: "60–90 min"
        case .over90: "90+ min"
        }
    }

    var accessibilityTitle: String {
        switch self {
        case .under30: "Under 30 minutes"
        case .to60: "30 to 60 minutes"
        case .to90: "60 to 90 minutes"
        case .over90: "90 minutes or more"
        }
    }

    init(minutes: Int) {
        self = minutes < 30 ? .under30 : minutes < 60 ? .to60 : minutes < 90 ? .to90 : .over90
    }
}

/// The kinds of session the lobby browses by, each one or two of the library's categories.
enum WorkoutType: String, CaseIterable, Identifiable {
    case recovery, endurance, tempo, threshold, vo2max, anaerobic, tests

    var id: Self { self }

    var title: String {
        switch self {
        case .recovery: "Recovery"
        case .endurance: "Endurance"
        case .tempo: "Tempo and sweet spot"
        case .threshold: "Threshold"
        case .vo2max: "VO2max"
        case .anaerobic: "Sprint and anaerobic"
        case .tests: "FTP tests"
        }
    }

    var categories: Set<WorkoutCategory> {
        switch self {
        case .recovery: [.recovery]
        case .endurance: [.endurance]
        // Torque is low-cadence work at tempo and sweet spot power.
        case .tempo: [.tempo, .sweetSpot, .torque]
        case .threshold: [.threshold]
        case .vo2max: [.vo2max]
        case .anaerobic: [.sprint, .anaerobic]
        case .tests: [.test]
        }
    }

    /// The category whose colour and symbol its tile wears.
    var category: WorkoutCategory {
        switch self {
        case .recovery: .recovery
        case .endurance: .endurance
        case .tempo: .sweetSpot
        case .threshold: .threshold
        case .vo2max: .vo2max
        case .anaerobic: .sprint
        case .tests: .test
        }
    }

    init(category: WorkoutCategory) {
        self = Self.allCases.first { $0.categories.contains(category) } ?? .endurance
    }
}

/// What's picked: a length, a type, either or both; picking a picked tile again clears it.
struct WorkoutBrowse: Equatable {
    var length: WorkoutLength?
    var type: WorkoutType?

    static func minutes(_ template: WorkoutTemplate) -> Int { template.durationMinutes(for: .indoor) }

    mutating func toggle(_ value: WorkoutLength) { length = length == value ? nil : value }
    mutating func toggle(_ value: WorkoutType) { type = type == value ? nil : value }

    func matches(_ template: WorkoutTemplate) -> Bool {
        (length == nil || WorkoutLength(minutes: Self.minutes(template)) == length)
            && (type == nil || type!.categories.contains(template.category))
    }

    /// The workouts picked, shortest first, leaving out `excluding` (today's, shown above them).
    func workouts(in templates: [WorkoutTemplate], excluding: String? = nil) -> [WorkoutTemplate] {
        templates.filter { matches($0) && $0.id != excluding }
            .sorted { (Self.minutes($0), $0.name) < (Self.minutes($1), $1.name) }
    }

    /// How many each length tile holds under the type picked, and each type tile under the length picked.
    func count(_ value: WorkoutLength, in templates: [WorkoutTemplate]) -> Int {
        WorkoutBrowse(length: value, type: type).workouts(in: templates).count
    }

    func count(_ value: WorkoutType, in templates: [WorkoutTemplate]) -> Int {
        WorkoutBrowse(length: length, type: value).workouts(in: templates).count
    }
}
