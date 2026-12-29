import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// A power meter and cadence sensor beside the trainer: the meter supplies ride power, power match holds it on the ERG
/// target, a dropout falls back to the trainer, and the ride is saved with its power source.
@MainActor
struct SensorRideTests {
    /// Steps by hand on the mock's own clock; seeded trainers ride the same noise every run.
    private func step(_ trainer: MockTrainer, seconds: Int) {
        for _ in 0..<(seconds * 2) { trainer.step() }
    }

    @Test func powerMatchHoldsThePowerMeterOnTheErgTarget() {
        let trainer = MockTrainer(connected: true, sensors: true, seed: 7)
        step(trainer, seconds: 5)
        trainer.setTargetPower(200)
        step(trainer, seconds: 90)
        // The meter reads 3% over the trainer, so the trainer is asked about 6 W less for the meter to read 200.
        let asked = trainer.trainerTarget ?? 0
        #expect((192...197).contains(asked), "asked \(asked)")
        #expect(trainer.metrics.powerSource == PowerSource(kind: .powerMeter, name: MockTrainer.powerMeter.name))
        #expect(trainer.metrics.cadenceSource == .cadenceSensor)
        #expect((trainer.metrics.powerMatch ?? 0) < 0)
        // The meter goes quiet: within the dropout window the trainer's power is the ride's and the target is plain.
        trainer.meterSends = false
        step(trainer, seconds: 4)
        #expect(trainer.trainerTarget == 200 && trainer.metrics.powerSource?.kind == .trainer && trainer.metrics.powerMatch == nil)
        trainer.meterSends = true
        step(trainer, seconds: 1)
        #expect(trainer.trainerTarget == asked || abs((trainer.trainerTarget ?? 0) - asked) <= 2, "the learned offset comes back")
        // Turned off: the trainer's power, the workout's target.
        trainer.setUsesPowerMeter(false)
        step(trainer, seconds: 1)
        #expect(trainer.trainerTarget == 200 && trainer.metrics.powerSource?.kind == .trainer)
        #expect(trainer.metrics.cadenceSource == .cadenceSensor, "the cadence sensor still leads")
    }

    @Test func powerMatchPausesThroughRepsOfThirtySecondsOrLess() throws {
        let trainer = MockTrainer(connected: true, sensors: true, seed: 7)
        step(trainer, seconds: 5)
        trainer.setTargetPower(200)
        step(trainer, seconds: 90)
        let asked = try #require(trainer.trainerTarget)
        #expect(asked < 200)
        trainer.pausePowerMatch(true)
        trainer.setTargetPower(400)
        step(trainer, seconds: 20)
        #expect(trainer.trainerTarget == 400 && trainer.metrics.powerMatch == nil, "the plain target through a short rep")
        trainer.pausePowerMatch(false)
        trainer.setTargetPower(200)
        #expect(abs((trainer.trainerTarget ?? 0) - asked) <= 2, "the offset learned before comes back")
        // The indoor ride pauses it on a 30/15's reps and not on its warm-up.
        let template = try #require(WorkoutLibrary.all.first { $0.id == "vo2-3015-3x13" })
        let ride = RideViewModel(session: nil, template: template, ftp: 250, profile: Fixtures.athlete, trainer: trainer)
        ride.start()
        #expect(trainer.powerMatchPaused == false)
        while let current = ride.player.current, current.durationSec > 30 || ride.player.ergWatts == nil { ride.skipInterval() }
        #expect(trainer.powerMatchPaused && trainer.trainerTarget == ride.player.ergWatts)
        ride.discard()
    }

    @Test func simIsNeverMatched() {
        let trainer = MockTrainer(connected: true, sensors: true)
        trainer.setTargetPower(250)
        step(trainer, seconds: 40)
        trainer.setSimulation(grade: 0.04, crr: 0.004)
        step(trainer, seconds: 5)
        #expect(trainer.trainerTarget == nil && trainer.target == nil)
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
        var clock = Date.now
        for _ in 0..<90 {
            trainer.step()
            trainer.step()
            for _ in 0..<10 {
                clock = clock.addingTimeInterval(0.1)
                ride.tick(dt: 0.1, now: clock)
            }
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
        #expect(BluetoothTrainer.kind(advertising: ["1826", "1818"]) == .trainer, "a trainer offering Cycling Power too")
        #expect(BluetoothTrainer.kind(advertising: ["1818"]) == .powerMeter)
        #expect(BluetoothTrainer.kind(advertising: ["1816"]) == .cadence)
        #expect(BluetoothTrainer.kind(advertising: ["180D"]) == .heartRate)
        let before = UserDefaults.standard.object(forKey: ZephyrPreferences.Key.usesPowerMeter)
        defer { UserDefaults.standard.set(before, forKey: ZephyrPreferences.Key.usesPowerMeter) }
        let trainer = BluetoothTrainer(usesPowerMeter: true)
        trainer.setUsesPowerMeter(false)
        #expect(!trainer.usesPowerMeter && !ZephyrPreferences.usesPowerMeter())
        #expect(!BluetoothTrainer(usesPowerMeter: ZephyrPreferences.usesPowerMeter()).usesPowerMeter, "the next ride's trainer")
    }
}
