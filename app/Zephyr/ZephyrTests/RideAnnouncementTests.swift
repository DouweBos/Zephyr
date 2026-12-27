import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The HUD's calm lines about the race round you: in free rides, never over a workout.
@MainActor
struct RideAnnouncementTests {
    @Test func aFreeRideSaysTheKOMLineIsComingAndAWorkoutStaysQuiet() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let route = try #require(RouteLibrary.aeolia.first { $0.segments.contains { $0.segment.kind == .climb } })
        let climb = try #require(route.segments.first { $0.segment.kind == .climb })
        app.startZephyrRide(route: route, startM: climb.endM - 700)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 300)
        ride.start()
        var clock = Date.now, said: RideAnnouncement?
        for _ in 0..<1200 where said == nil {
            clock = clock.addingTimeInterval(0.1)
            ride.tick(dt: 0.1, now: clock)
            if ride.announcement?.kind == .kom { said = ride.announcement }
        }
        #expect(said?.message.hasSuffix(climb.segment.name) == true)
        ride.startWorkout(try #require(WorkoutLibrary.templates(in: .endurance).first))
        ride.second()
        #expect(ride.announcement == nil)
    }
}
