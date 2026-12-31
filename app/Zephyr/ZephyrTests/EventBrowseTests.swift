import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The events browser: filters by type and level, and what starts in the next 60 minutes apart from later.
@MainActor
struct EventBrowseTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ id: String, _ kind: RideEvent.Kind, inMinutes: Double, summit: Bool = false, leader: Double? = nil,
                       workout: String? = nil) -> RideEvent {
        let start = now.addingTimeInterval(inMinutes * 60)
        return RideEvent(id: id, kind: kind, name: id, start: start, routeID: "polder-loop", laps: 1, workoutID: workout, fieldSize: 20,
                         isSummitFinish: summit, leaderWattsPerKg: leader, penOpens: start.addingTimeInterval(-600),
                         closes: kind == .race ? start : start.addingTimeInterval(600))
    }

    private var events: [RideEvent] {
        [
            event("gone", .race, inMinutes: -30),
            event("late-join", .groupRide, inMinutes: -5, leader: 2.0),
            event("race", .race, inMinutes: 20),
            event("summit", .race, inMinutes: 50, summit: true),
            event("tempo-train", .groupRide, inMinutes: 90, leader: 3.0),
            event("easy-spin", .groupWorkout, inMinutes: 120, workout: "nope"),
        ]
    }

    @Test func theNextHourIsApartFromLaterAndClosedEventsAreGone() {
        let split = EventBrowse().split(events, at: now)
        #expect(split.soon.map(\.id) == ["late-join", "race", "summit"])
        #expect(split.later.map(\.id) == ["tempo-train", "easy-spin"])
    }

    @Test func typesAndLevelsFilterTheCalendar() {
        #expect(EventType(event("x", .race, inMinutes: 0, summit: true)) == .summit)
        #expect(EventBrowse(type: .summit).split(events, at: now).soon.map(\.id) == ["summit"])
        #expect(EventBrowse(type: .groupRide).split(events, at: now).later.map(\.id) == ["tempo-train"])
        #expect(EventBrowse(level: .easy).split(events, at: now).soon.map(\.id) == ["late-join"])
        #expect(EventBrowse(level: .hard).split(events, at: now).later.map(\.id) == ["tempo-train"])
        #expect(EventBrowse.types(in: events) == [.race, .summit, .groupRide, .groupWorkout])
        #expect(EventBrowse.types(in: [event("r", .race, inMinutes: 5)]) == [.race])
    }

    @Test func aGroupWorkoutsLevelIsItsWorkoutsKind() throws {
        let threshold = try #require(WorkoutLibrary.families.first { $0.category == .threshold })
        let sweetSpot = try #require(WorkoutLibrary.families.first { $0.category == .sweetSpot })
        #expect(EventLevel(event("t", .groupWorkout, inMinutes: 0, workout: threshold.id)) == .hard)
        #expect(EventLevel(event("s", .groupWorkout, inMinutes: 0, workout: sweetSpot.id)) == .moderate)
        #expect(EventLevel(event("r", .groupRide, inMinutes: 0, leader: 2.5)) == .moderate)
    }
}
