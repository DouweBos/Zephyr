// Utilities/Format.swift
// Zephyr
//
// How durations, loads and days read everywhere.

import Foundation
import ZephyrKit

enum Format {
    /// "45m", "1h", "2h 30m".
    static func minutes(_ minutes: Int) -> String {
        let hours = minutes / 60, mins = minutes % 60
        if hours == 0 { return "\(mins)m" }
        return mins == 0 ? "\(hours)h" : "\(hours)h \(mins)m"
    }

    /// A workout's length on the trainer, "48m indoors" where that differs from the length its name gives ("Endurance
    /// 60"): indoor endurance is trimmed, and a bare "48m" beside that name reads as a mistake.
    static func indoorLength(_ template: WorkoutTemplate) -> String {
        let indoor = template.durationMinutes(for: .indoor)
        return indoor == template.durationMinutes() ? minutes(indoor) : "\(minutes(indoor)) indoors"
    }

    /// "4:05" or "1:04:05", for timers.
    static func clock(_ seconds: Int) -> String {
        let total = max(0, seconds)
        let hours = total / 3600, mins = (total % 3600) / 60, secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, mins, secs) : String(format: "%d:%02d", mins, secs)
    }

    static func tss(_ value: Double) -> String { "\(Int(value.rounded())) TSS" }

    static func watts(_ value: Double?) -> String { value.map { "\(Int($0.rounded())) W" } ?? "– W" }

    /// "Today", "Tomorrow", or "Thursday".
    static func relativeDay(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.training
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) { return "Tomorrow" }
        return date.formatted(.dateTime.weekday(.wide))
    }

    static func dayMonth(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }
}

extension PlannedSession {
    var rideTemplate: WorkoutTemplate? { kind.isRide ? WorkoutLibrary.template(id: kind.templateID) : nil }
    var strengthTemplate: StrengthSessionTemplate? { kind.isStrength ? StrengthLibrary.session(id: kind.templateID) : nil }

    var title: String { rideTemplate?.name ?? strengthTemplate?.name ?? "Session" }

    var symbol: String {
        if let rideTemplate { return rideTemplate.category.symbol }
        return strengthTemplate?.focus.symbol ?? "figure.strengthtraining.traditional"
    }

    var categoryTitle: String {
        if let rideTemplate { return rideTemplate.category.title }
        return strengthTemplate.map { "Strength · \($0.focus.title)" } ?? "Strength"
    }
}

extension SessionSwap {
    /// What a session was before the swap, by name.
    static func name(of kind: SessionKind) -> String {
        switch kind {
        case .ride(let id, _): WorkoutLibrary.template(id: id)?.name ?? "the planned ride"
        case .strength(let id): StrengthLibrary.session(id: id)?.name ?? "strength"
        }
    }
}
