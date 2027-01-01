// Domain/StrengthLibraryFilter.swift
// Zephyr
//
// What the Library's strength section shows: sessions by equipment, length and focus, exercises by movement pattern.

import Foundation
import ZephyrKit

enum LibrarySection: String, CaseIterable, Identifiable {
    case rides, strength

    var id: String { rawValue }
    var title: String { self == .rides ? "Rides" : "Strength" }
}

enum StrengthLength: String, CaseIterable, Identifiable {
    case any, upTo30, thirtyTo40, over40

    var id: String { rawValue }

    var title: String {
        switch self {
        case .any: "Any length"
        case .upTo30: "Up to 30 min"
        case .thirtyTo40: "30–40 min"
        case .over40: "Over 40 min"
        }
    }

    func contains(_ minutes: Int) -> Bool {
        switch self {
        case .any: true
        case .upTo30: minutes <= 30
        case .thirtyTo40: minutes > 30 && minutes <= 40
        case .over40: minutes > 40
        }
    }
}

struct StrengthLibraryFilter: Equatable {
    var equipment: Equipment
    var length = StrengthLength.any
    var focus: StrengthFocus?

    var isFiltering: Bool { length != .any || focus != nil }

    /// Sessions written for one kind of equipment (bodyweight) show only when it's chosen; the rest suit any.
    func sessions(_ all: [StrengthSessionTemplate]) -> [StrengthSessionTemplate] {
        all.filter { session in
            (session.equipment?.contains(equipment) ?? true)
                && length.contains(session.durationMinutes)
                && (focus == nil || session.focus == focus)
        }
    }

    /// Exercises by movement pattern, in the pattern's order.
    static func exercisesByPattern(_ all: [Exercise]) -> [(pattern: MovementPattern, exercises: [Exercise])] {
        MovementPattern.allCases.compactMap { pattern in
            let exercises = all.filter { $0.pattern == pattern }
            return exercises.isEmpty ? nil : (pattern, exercises)
        }
    }

    mutating func clear() {
        length = .any
        focus = nil
    }
}
