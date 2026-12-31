import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Switching mid-ride between a free ride and a workout: the trainer eases across, the ride keeps both parts and the
/// plan counts the workout's.
@MainActor
struct RideSwitchTests {
    private func ride(seconds: Int, _ ride: ZephyrRideSession, from start: inout Date) {
        for _ in 0..<(seconds * 10) {
            start = start.addingTimeInterval(0.1)
            ride.tick(dt: 0.1)
        }
    }

    @Test func todaysWorkoutStartsPartWayThroughAFreeRideAndCountsAsTheSession() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 160)
        ride.start()
        var clock = Date.now
        self.ride(seconds: 120, ride, from: &clock)
        #expect(trainer.target == nil && trainer.simulationWrites > 0)

        let session = try #require(app.plannedRideThisWeek)
        let today = (template: try #require(session.rideTemplate), session: session)
        app.startWorkoutInRide(today.template, session: today.session)
        #expect(ride.isRidingWorkout && ride.title == today.template.name)
        // The first target is reached over the handover from the 160 W being ridden, never in one jump.
        let target = try #require(ride.player?.targetWatts)
        var seen: [Int] = []
        for _ in 0...TrainerHandover.longestSeconds {
            self.ride(seconds: 1, ride, from: &clock)
            seen.append(trainer.target ?? 0)
        }
        #expect(seen.first.map { abs($0 - 160) < abs(target - 160) } ?? false)
        #expect(zip(seen, seen.dropFirst()).allSatisfy { abs($1 - $0) <= abs(target - 160) / 4 + 2 })
        #expect(seen.last == ride.player?.targetWatts)

        // Ridden on target for a quarter of an hour, then finished.
        for _ in 0..<900 {
            trainer.simulate(power: ride.player?.askedWatts ?? 160)
            self.ride(seconds: 1, ride, from: &clock)
        }
        ride.finish()
        app.saveRide()
        await app.rideUpload?.value
        let activity = try #require(ride.savedActivity)
        #expect(activity.name == today.template.name)
        #expect(activity.plannedSessionID == today.session.id)
        #expect(activity.laps.count == 2 && activity.laps[1].startSec >= 120)
        let part = try #require(activity.sessionTSS)
        #expect(part < (activity.tss ?? 0))
        #expect(ride.compliance?.intervals.isEmpty == false)
        #expect(app.training.session(id: today.session.id)?.status == .completed)
    }

    @Test func aWorkoutDropsBackToFreeRideAndTheRoadEasesIn() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let route = try #require(EngineRoutes.route(id: "beech-hills"))
        app.startZephyrRide(route: route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 200)
        ride.start()
        var clock = Date.now
        let template = try #require(WorkoutLibrary.templates(in: .sweetSpot).first)
        ride.startWorkout(template)
        // On a named route the workout is laid along the road from here, for the minimap and profile.
        #expect(ride.workout?.startM == ride.distance)
        self.ride(seconds: 300, ride, from: &clock)
        let writes = trainer.simulationWrites
        ride.dropWorkout()
        #expect(!ride.isRidingWorkout && ride.player == nil && ride.title == route.name)
        self.ride(seconds: 1, ride, from: &clock)
        // Off the target at once; the road's grade comes in from flat over the handover.
        #expect(trainer.target == nil)
        #expect(trainer.simulationWrites > writes)
        #expect(abs(trainer.grade ?? 1) <= abs(ride.grade * ride.difficulty) + 0.001)
        self.ride(seconds: 120, ride, from: &clock)
        ride.finish()
        let activity = try #require(ride.savedActivity)
        #expect(activity.name == template.name)
        #expect(activity.laps.count == 2)
        #expect(activity.sessionTSS != nil)
        #expect(activity.plannedSessionID == nil)
    }

    @Test func aWorkoutCanStartOnlyWhenNoneIsUnderWay() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        let first = try #require(WorkoutLibrary.templates(in: .endurance).first)
        let second = try #require(WorkoutLibrary.templates(in: .threshold).first)
        ride.startWorkout(first)
        ride.startWorkout(second)
        #expect(ride.template?.id == first.id)
        // On a free ride the road ahead isn't built yet, so the workout isn't laid along it.
        #expect(ride.workout == nil)
        var clock = Date.now
        self.ride(seconds: 5, ride, from: &clock)
        ride.markLap()
        ride.markLap()
        // One lap a second at most: a double press is one lap.
        #expect(ride.lapCount == 2)
    }
}
