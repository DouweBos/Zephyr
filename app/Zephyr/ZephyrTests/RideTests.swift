import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct RideTests {
    private func makeRide(trainer: MockTrainer? = nil) -> RideViewModel {
        let template = WorkoutLibrary.templates(in: .sweetSpot)[0]
        return RideViewModel(session: nil, template: template, ftp: 250, profile: Fixtures.athlete, trainer: trainer ?? MockTrainer(connected: true))
    }

    @Test func ergFollowsTheWorkoutTarget() {
        let trainer = MockTrainer(connected: true)
        let ride = makeRide(trainer: trainer)
        ride.start()
        #expect(ride.player.targetWatts != nil)
        ride.toggleErg()
        #expect(ride.player.isErgPaused)
        ride.discard()
    }

    @Test func skipMovesToTheNextInterval() {
        let ride = makeRide()
        ride.start()
        let first = ride.player.currentIndex
        ride.skipInterval()
        #expect(ride.player.currentIndex != first)
        ride.discard()
    }

    @Test func intensityStepsByFivePercent() {
        let ride = makeRide()
        ride.start()
        ride.adjustIntensity(up: true)
        #expect(abs(ride.player.intensity - 1.05) < 0.001)
        ride.discard()
    }

    @Test func finishedRideIsSavedAsAnActivity() throws {
        let app = AppSession.mock()
        app.startRide(template: WorkoutLibrary.templates(in: .endurance)[0])
        let ride = try #require(app.ride)
        let before = app.training.activities.count
        ride.start()
        for _ in 0..<120 { ride.tick() }
        ride.finish()
        #expect(ride.savedActivity != nil)
        #expect(app.training.activities.count == before + 1)
    }

    @Test func shortRidesAreNotSaved() {
        let ride = makeRide()
        ride.start()
        for _ in 0..<10 { ride.tick() }
        ride.finish()
        #expect(ride.savedActivity == nil)
    }

    @Test func allOutStepsReleaseTheTrainer() throws {
        let trainer = MockTrainer(connected: true)
        let template = try #require(WorkoutLibrary.template(id: "test-ftp20"))
        let ride = RideViewModel(session: nil, template: template, ftp: 250, profile: Fixtures.athlete, trainer: trainer)
        ride.start()
        #expect(trainer.target != nil)
        while ride.player.current?.allOut != true { ride.skipInterval() }
        #expect(trainer.target == nil)
        ride.discard()
    }

    @Test func testRideOffersItsFTPAndSetsItWhenAccepted() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startRide(template: try #require(WorkoutLibrary.template(id: "test-ftp20")))
        let ride = try #require(app.ride)
        ride.start()
        trainer.simulate(power: 300)
        for _ in 0..<1300 { ride.tick() }
        ride.finish()
        #expect(ride.suggestedFTP == 279)
        #expect(ride.testResults.first?.label == "FTP")
        #expect(ride.suggestionIsNoise == !FitnessTest.isRealChange(279, from: ride.ftp))
        ride.acceptSuggestedFTP()
        // FTP and threshold HR go up as two settings ops side by side.
        await eventually { app.training.profile.ftpOverride == 279 && app.training.profile.thresholdHeartRateOverride == 150 }
        #expect(app.training.profile.ftpOverride == 279)
        #expect(ride.acceptedFTP)
        // The mock strap reads 150 bpm throughout, so the test's last 20 minutes set threshold HR to it.
        #expect(app.training.profile.thresholdHeartRateOverride == 150)
    }
}
