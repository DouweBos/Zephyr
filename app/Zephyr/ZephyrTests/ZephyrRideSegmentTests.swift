import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Segments in Zephyr Ride (spec/composites/zephyr-ride.md): timed live with the group, shown at the finish, saved on
/// the activity and read back as records on the next ride.
@MainActor
struct ZephyrRideSegmentTests {
    private func rideTheSprint(_ app: AppSession, power: Double) throws -> ZephyrRideSession {
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "harbour-crit")))
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: power)
        ride.start()
        let start = Date.now
        var sawLive = false
        for k in 1...1200 {
            ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1))
            if ride.liveSegment?.segment.id == "havenmouth-sprint" { sawLive = true }
        }
        #expect(sawLive, "the live card shows inside the sprint")
        return ride
    }

    @Test func theSprintIsTimedShownAndSaved() throws {
        let app = AppSession.mock()
        let ride = try rideTheSprint(app, power: 260)
        let result = try #require(ride.segments.efforts.first { $0.segmentID == "havenmouth-sprint" })
        #expect(result.seconds > 20 && result.seconds < 120)
        #expect(!result.erg, "a free ride rides the road")
        #expect(!result.field.isEmpty, "the group rode it too")
        #expect(ride.previousBest(on: "havenmouth-sprint", before: result) == nil, "first time timed")
        ride.finish()
        let saved = try #require(ride.savedActivity?.segmentEfforts)
        #expect(saved.contains { $0.segmentID == "havenmouth-sprint" })
        app.closeZephyrRide()

        // The next ride knows your record and races its ghost.
        let again = try rideTheSprint(app, power: 300)
        #expect(again.history.personalRecord(on: "havenmouth-sprint")?.effort.seconds == result.seconds)
        let second = try #require(again.segments.efforts.first { $0.segmentID == "havenmouth-sprint" })
        #expect(second.seconds < result.seconds)
        #expect(again.previousBest(on: "havenmouth-sprint", before: second) == result.seconds)
    }

    @Test func aWorkoutInErgStillTimesSegmentsAndMarksThem() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let template = try #require(WorkoutLibrary.template(id: "tempo-sprint-6x3"))
        let route = try #require(RouteLibrary.route(id: "harbour-crit"))
        app.openZephyrRide(template: template)
        app.startZephyrRide(route: route, workout: RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp,
                                                                physics: app.ridePhysics, route: route, startM: 0))
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: 200)
        ride.start()
        let start = Date.now
        for k in 1...1200 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        #expect(ride.isInWorkout, "the HUD keeps segments to one line")
        let effort = try #require(ride.segments.efforts.first)
        #expect(effort.erg)
    }
}
