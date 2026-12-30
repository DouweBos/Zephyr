import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// A power meter and cadence sensor beside the trainer: the meter supplies ride power, power match holds it on the ERG
/// target, a dropout falls back to the trainer, and the ride is saved with its power source.
@MainActor
struct SensorRideTests {
    /// An indoor ride's ERG target over a long steady step, the mock trainer stepped beside the engine.
    private func steady(_ trainer: MockTrainer) throws -> RideViewModel {
        let template = try #require(WorkoutLibrary.template(id: "thr-2x20"))
        let ride = RideViewModel(session: nil, template: template, ftp: 210, profile: Fixtures.athlete, trainer: trainer)
        ride.start()
        while (ride.player.current?.durationSec ?? 0) < 1200 { ride.skipInterval() }
        return ride
    }

    private func ride(_ ride: RideViewModel, _ trainer: MockTrainer, seconds: Int) {
        for _ in 0..<seconds {
            trainer.step()
            trainer.step()
            ride.tick()
        }
    }

    @Test func powerMatchHoldsThePowerMeterOnTheErgTarget() throws {
        let trainer = MockTrainer(connected: true, sensors: true, seed: 7)
        let ride = try steady(trainer)
        self.ride(ride, trainer, seconds: 90)
        // The meter reads 3% over the trainer, so the trainer is asked a few watts less for the meter to read the target.
        let target = try #require(trainer.target), asked = try #require(trainer.trainerTarget)
        #expect(asked < target && Double(asked) > Double(target) * 0.95, "asked \(asked) for \(target)")
        #expect(trainer.metrics.powerSource == PowerSource(kind: .powerMeter, name: MockTrainer.powerMeter.name))
        #expect(trainer.metrics.cadenceSource == .cadenceSensor)
        #expect((trainer.metrics.powerMatch ?? 0) < 0)
        // The meter goes quiet: the trainer's power is the ride's and the target is plain.
        trainer.meterSends = false
        self.ride(ride, trainer, seconds: 4)
        #expect(trainer.trainerTarget == target && trainer.metrics.powerSource?.kind == .trainer && trainer.metrics.powerMatch == nil)
        trainer.meterSends = true
        self.ride(ride, trainer, seconds: 2)
        #expect(abs((trainer.trainerTarget ?? 0) - asked) <= 2, "the learned offset comes back")
        // Turned off: the trainer's power, the workout's target.
        trainer.setUsesPowerMeter(false)
        self.ride(ride, trainer, seconds: 2)
        #expect(trainer.trainerTarget == target && trainer.metrics.powerSource?.kind == .trainer)
        #expect(trainer.metrics.cadenceSource == .cadenceSensor, "the cadence sensor still leads")
        ride.discard()
    }

    @Test func powerMatchPausesThroughRepsOfThirtySecondsOrLess() throws {
        let trainer = MockTrainer(connected: true, sensors: true, seed: 7)
        let template = try #require(WorkoutLibrary.all.first { $0.id == "vo2-3015-3x13" })
        let ride = RideViewModel(session: nil, template: template, ftp: 250, profile: Fixtures.athlete, trainer: trainer)
        ride.start()
        self.ride(ride, trainer, seconds: 90)
        #expect(!trainer.powerMatchPaused && trainer.trainerTarget != trainer.target, "matched through the warm-up")
        while let current = ride.player.current, current.durationSec > 30 || ride.player.ergWatts == nil { ride.skipInterval() }
        self.ride(ride, trainer, seconds: 1)
        #expect(trainer.powerMatchPaused && trainer.trainerTarget == trainer.target, "the plain target through a short rep")
        ride.discard()
    }

    @Test func simIsNeverMatched() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        trainer.connect(MockTrainer.kickr)
        trainer.connect(MockTrainer.powerMeter)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "beech-hills")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        for _ in 0..<40 {
            trainer.step()
            trainer.step()
            ride.second()
        }
        #expect(trainer.grade != nil && trainer.trainerTarget == nil && trainer.target == nil)
        ride.discard()
    }

    @Test func aRideIsSavedWithThePowerSourceThatSuppliedIt() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        trainer.connect(MockTrainer.kickr)
        trainer.connect(MockTrainer.powerMeter)
        trainer.connect(MockTrainer.cadence)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "beech-hills")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        for _ in 0..<90 {
            trainer.step()
            trainer.step()
            for _ in 0..<10 { ride.tick(dt: 0.1) }
        }
        ride.finish()
        let activity = try #require(ride.savedActivity)
        #expect(activity.powerSource == PowerSource(kind: .powerMeter, name: MockTrainer.powerMeter.name))
        let file = FITEncoder.encode(activity)
        #expect(file.range(of: Data(MockTrainer.powerMeter.name.utf8)) != nil)
        // The trainer, cadence sensor and strap are named too.
        let kinds = Set((activity.devices ?? []).map(\.kind))
        #expect(kinds == [.trainer, .powerMeter, .cadence, .heartRate])
        for device in [MockTrainer.kickr, MockTrainer.cadence, MockTrainer.strap] {
            #expect(file.range(of: Data(device.name.utf8)) != nil, "\(device.name) in the FIT file")
        }
    }
}

extension SensorRideTests {
    @Test func devicesTakeTheirRoleFromWhatTheyAdvertiseAndThePowerSourceIsKept() {
        #expect(TrainerLink.kind(advertising: ["1826", "1818"]) == .trainer, "a trainer offering Cycling Power too")
        #expect(TrainerLink.kind(advertising: ["1818"]) == .powerMeter)
        #expect(TrainerLink.kind(advertising: ["1816"]) == .cadence)
        #expect(TrainerLink.kind(advertising: ["180D"]) == .heartRate)
        let before = UserDefaults.standard.object(forKey: ZephyrPreferences.Key.usesPowerMeter)
        defer { UserDefaults.standard.set(before, forKey: ZephyrPreferences.Key.usesPowerMeter) }
        let trainer = BluetoothTrainer(usesPowerMeter: true)
        trainer.setUsesPowerMeter(false)
        #expect(!trainer.usesPowerMeter && !ZephyrPreferences.usesPowerMeter())
        #expect(!BluetoothTrainer(usesPowerMeter: ZephyrPreferences.usesPowerMeter()).usesPowerMeter, "the next ride's trainer")
    }
}
