// Mocks/MockRiders.swift
// Zephyr
//
// The mock's fixture riders, each with a backend of their own in JavaScriptCore: seeded with their profile and rides as
// if they'd used Zephyr a while, and asked for their first answers before the session opens, so screens have data.

import Foundation
import ZephyrKit

/// A fixture rider's backend and the cache its first answers filled.
@MainActor
final class MockRider {
    let transport: MockBackendTransport
    let store: MemoryLocalStore

    private init(transport: MockBackendTransport, store: MemoryLocalStore) {
        self.transport = transport
        self.store = store
    }

    /// Sam (and anyone else) is the fixture athlete with four months of rides; Alex a lighter climber with six weeks;
    /// Robin hasn't onboarded.
    static func make(id riderID: String?, onboarded: Bool) -> MockRider {
        let (profile, activities, onboarded) = fixture(for: riderID, onboarded: onboarded)
        let userID = riderID ?? "mock-sam"
        let backend = MockBackend.shared
        do {
            let id = try backend.backend(template: "\(userID)-\(onboarded)") {
                [
                    "userId": userID,
                    "profile": try json(profile),
                    "onboarded": onboarded,
                    "activities": try json(onboarded ? activities : []),
                    "timeZone": Calendar.training.timeZone.identifier,
                    "trainingArea": ["latitude": 52.09, "longitude": 5.12],
                    "historyWeeks": 8,
                    // Connected as if the rider had signed in to them; today's ride waits on Strava for the first import,
                    // and a new rider's recent rides wait there for onboarding's Connect Strava.
                    "connections": onboarded ? ["strava", "garmin"] : [],
                    "providerRides": ["strava": try json(onboarded ? [stravaRide(userID)] : stravaHistory(activities))]
                ]
            }
            let transport = MockBackendTransport(backend: backend, id: id, userID: userID)
            return MockRider(transport: transport, store: MemoryLocalStore(try firstAnswers(transport, streams: activities)))
        } catch {
            fatalError("The mock backend didn't start: \(error)")
        }
    }

    private static func firstAnswers(_ transport: MockBackendTransport, streams fixtures: [Activity]) throws -> LocalSnapshot {
        struct Activities: Decodable { var activities: [Activity] }
        struct Workouts: Decodable { var workouts: [CustomWorkout] }
        let profile = try transport.get("api/profile", as: ProfileAnswer.self)
        let plan = try transport.get("api/plan", as: PlanAnswer.self)
        // Lists leave streams out; the fixture rides carry theirs, as rides recorded here would.
        let streams = Dictionary(fixtures.map { ($0.id, $0.streams) }) { first, _ in first }
        let activities = try transport.get("api/activities", as: Activities.self).activities.map { ride in
            var ride = ride
            if ride.streams == nil { ride.streams = streams[ride.id] ?? nil }
            return ride
        }
        return LocalSnapshot(profile: profile.profile, onboarded: profile.onboarded, plan: plan.plan, revision: plan.revision,
                             actions: plan.actions, activities: activities,
                             customWorkouts: try transport.get("api/workouts", as: Workouts.self).workouts,
                             today: try? transport.get("api/today", as: TodayAnswer.self), refreshedAt: .now,
                             progress: try transport.get("api/progress?range=all", as: ProgressAnswer.self),
                             progression: try transport.get("api/achievements", as: Progression.self),
                             changesCursor: try transport.get("api/changes", as: ChangesAnswer.self).cursor,
                             events: eventDays(transport))
    }

    /// Today's and tomorrow's calendars, so Zephyr Ride's events show even with `-ZephyrMockOffline`.
    private static func eventDays(_ transport: MockBackendTransport) -> [String: EventsAnswer] {
        let today = Date.now
        let days = [today, Calendar.training.date(byAdding: .day, value: 1, to: today) ?? today].map { ISO8601.day($0) }
        let zone = Calendar.training.timeZone.identifier.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "UTC"
        let answers = days.compactMap { try? transport.get("api/events?day=\($0)&tz=\(zone)", as: EventsAnswer.self) }
        return Dictionary(answers.map { ($0.day, $0) }) { first, _ in first }
    }

    /// Today's ride, ridden on Strava and waiting there until the first import.
    private static func stravaRide(_ userID: String) -> Activity {
        var ride = Fixtures.recordedRide(on: .now)
        ride.id = "strava-mock-today-\(userID)"
        ride.source = .strava
        ride.name = "Lunch Ride"
        return ride
    }

    /// The last two weeks of the fixture history, as Strava holds them.
    private static func stravaHistory(_ activities: [Activity]) -> [Activity] {
        activities.filter { $0.startDate > .now.addingTimeInterval(-14 * 86_400) }.map { ride in
            var ride = ride
            ride.id = "strava-\(ride.id)"
            ride.source = .strava
            return ride
        }
    }

    private static func json(_ value: some Encodable) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder.zephyr.encode(value))
    }

    // swiftlint:disable:next large_tuple
    private static func fixture(for riderID: String?, onboarded: Bool) -> (AthleteProfile, [Activity], Bool) {
        // Route ids only: building the routes here would build the whole island on the main thread before the window shows.
        var activities = Fixtures.zephyrRouteRides(Fixtures.activities(), routeIDs: ["polder-ring", "harbour-crit", "beech-hills", "alpe-dhuez"])
        // The fixture import ride arrives through the mock Strava connection instead.
        activities.removeAll { Calendar.training.isDateInToday($0.startDate) }
        var profile = Fixtures.athlete
        switch riderID {
        case "mock-alex":
            profile.name = "Alex"
            profile.focus = .climbing
            profile.weightKg = 62
            profile.weeklyHours = 7
            profile.ftpOverride = 262
            let cutoff = Date.now.addingTimeInterval(-42 * 86_400)
            activities = activities.filter { $0.startDate > cutoff }.map { var ride = $0; ride.id = "alex-" + ride.id; return ride }
            return (profile, activities, onboarded)
        case "mock-robin":
            profile = AthleteProfile()
            profile.name = "Robin"
            return (profile, [], false)
        default:
            return (profile, activities, onboarded)
        }
    }
}
