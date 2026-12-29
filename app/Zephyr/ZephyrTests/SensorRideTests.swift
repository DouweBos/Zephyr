import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// A power meter and cadence sensor beside the trainer: the meter supplies ride power, power match holds it on the ERG
/// target, a dropout falls back to the trainer, and the ride is saved with its power source.
@MainActor
struct SensorRideTests {
    private func step(_ trainer: MockTrainer, seconds: Int) {
        for _ in 0..<(seconds * 2) { trainer.step() }
    }

    @Test func powerMatchHoldsThePowerMeterOnTheErgTarget() {
        let trainer = MockTrainer(connected: true, sensors: true)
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
