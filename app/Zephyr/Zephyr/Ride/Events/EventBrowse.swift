// Ride/Events/EventBrowse.swift
// Zephyr
//
// The events browser's filters: by type (what the calendar has: races, summit finishes, group rides, group workouts)
// and by level, with what starts in the next hour apart from the rest.

import Foundation
import ZephyrKit

/// An event's type as the browser filters it: a race to a summit is its own type.
enum EventType: String, CaseIterable, Identifiable {
    case race, summit, groupRide, groupWorkout

    var id: Self { self }

    var title: String {
        switch self {
        case .race: "Races"
        case .summit: "Summit finishes"
        case .groupRide: "Group rides"
        case .groupWorkout: "Group workouts"
        }
    }

    var symbol: String {
        switch self {
        case .race: "flag.checkered"
        case .summit: "mountain.2.fill"
        case .groupRide: "person.3.fill"
        case .groupWorkout: "figure.indoor.cycle"
        }
    }

    init(_ event: RideEvent) {
        switch event.kind {
        case .race: self = event.isSummitFinish ? .summit : .race
        case .groupRide: self = .groupRide
        case .groupWorkout: self = .groupWorkout
        }
    }
}

/// How hard an event rides: a group ride by its leader's W/kg, a group workout by its workout's kind; races are hard.
enum EventLevel: String, CaseIterable, Identifiable {
    case easy, moderate, hard

    var id: Self { self }

    var title: String {
        switch self {
        case .easy: "Easy"
        case .moderate: "Moderate"
        case .hard: "Hard"
        }
    }

    init(_ event: RideEvent, workout: (String) -> WorkoutTemplate? = WorkoutLibrary.template(id:)) {
        switch event.kind {
        case .race:
            self = .hard
        case .groupRide:
            let pace = event.leaderWattsPerKg ?? event.band.map { ($0.lowerBound + $0.upperBound) / 2 } ?? 2
            self = pace < 2.2 ? .easy : pace < 2.9 ? .moderate : .hard
        case .groupWorkout:
            switch event.workoutID.flatMap(workout)?.category {
            case .recovery, .endurance, nil: self = .easy
            case .tempo, .sweetSpot, .torque: self = .moderate
            default: self = .hard
            }
        }
    }
}

struct EventBrowse: Equatable {
    /// Nil for every type, every level.
    var type: EventType?
    var level: EventLevel?

    static let soon: TimeInterval = 3_600

    func matches(_ event: RideEvent) -> Bool {
        (type == nil || EventType(event) == type) && (level == nil || EventLevel(event) == level)
    }

    /// The types `events` hold, in the browser's order, so a chip never filters to nothing.
    static func types(in events: [RideEvent]) -> [EventType] {
        let present = Set(events.map(EventType.init))
        return EventType.allCases.filter(present.contains)
    }

    /// What starts within the hour (or is taking riders now), and what starts later, each matching the filters.
    func split(_ events: [RideEvent], at now: Date) -> (soon: [RideEvent], later: [RideEvent]) {
        let open = events.filter { matches($0) && ($0.availability(at: now) != .closed || $0.start > now) }
        let soon = open.filter { $0.start <= now.addingTimeInterval(Self.soon) }
        return (soon, open.filter { $0.start > now.addingTimeInterval(Self.soon) })
    }
}
