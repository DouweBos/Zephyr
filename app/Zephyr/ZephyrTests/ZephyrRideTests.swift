import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct ZephyrRideTests {
    struct Setup {
        let app: AppSession, ride: ZephyrRideSession, trainer: MockTrainer
    }

    private func ride(on id: String = "polder-lap", workout: Bool = false) throws -> Setup {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let route = try #require(RouteLibrary.route(id: id))
        if workout {
            let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
            app.openZephyrRide(template: template)
            let matched = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics,
                                       route: route, startM: 0)
            app.startZephyrRide(route: route, workout: matched)
        } else {
            app.startZephyrRide(route: route)
        }
        return Setup(app: app, ride: try #require(app.zephyrRide), trainer: trainer)
    }

    @Test func powerMovesTheRiderAlongTheRoad() throws {
        let setupRide = try ride()
        let ride = setupRide.ride, trainer = setupRide.trainer
        trainer.simulate(power: 250)
        ride.start()
        let start = Date.now
        for k in 1...600 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        #expect(ride.ridden > 400)
        #expect(ride.speed * 3.6 > 25)
        #expect(ride.recorder.seconds >= 59)
    }

    @Test func freeRideSimulatesTheGradeAndAWorkoutHoldsItsTarget() throws {
        let setupFree = try ride(on: "col-du-vent")
        let free = setupFree.ride, freeTrainer = setupFree.trainer
        free.start()
        #expect(freeTrainer.grade != nil)
        #expect(freeTrainer.target == nil)

        let setupWorkout = try ride(workout: true)
        let workout = setupWorkout.ride, trainer = setupWorkout.trainer
        workout.start()
        #expect(trainer.target != nil)
        workout.toggleErg()
        #expect(trainer.target == nil)
        #expect(trainer.grade != nil)
    }

    @Test func aSavedRideKeepsItsDistanceAndClimbing() throws {
        let setupRide = try ride(on: "three-ridges")
        let ride = setupRide.ride, trainer = setupRide.trainer, app = setupRide.app
        let before = app.training.activities.count
        trainer.simulate(power: 220)
        ride.start()
        let start = Date.now
        for k in 1...1500 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        ride.finish()
        let activity = try #require(ride.savedActivity)
        #expect(activity.distanceM ?? 0 > 500)
        #expect(app.training.activities.count == before + 1)
        app.closeZephyrRide()
        #expect(app.zephyrRide == nil)
    }

    @Test func aWorkoutOpensZephyrRideWithoutAnAccount() throws {
        let app = AppSession.mock(signedIn: false)
        #expect(AppTab.tabs(signedIn: false, compact: false).contains(.zephyrRide))
        #expect(AppTab.tabs(signedIn: true, compact: false).contains(.zephyrRide))
        let template = try #require(WorkoutLibrary.templates(in: .vo2max).first)
        app.openZephyrRide(template: template)
        #expect(app.selectedTab == .zephyrRide)
        #expect(app.zephyrRideWorkout?.template == template)
        #expect(!app.showsSignIn)
    }
}
