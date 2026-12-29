import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The trainer card's settings and the devices round it, on the mock trainer only: road feel and its strength, the
/// trainer and a rider's sensors connecting again at launch, power meter calibration, a Zwift Play's buzz on a shift and
/// a key from a remote that types. Renders the card to `build/snapshots/devices/`.
@MainActor
@Suite(.serialized)
struct TrainerDevicesTests {
    private func sam() -> Rider {
        let account = MockAccountAuth.fixtures[0]
        let rider = Rider(id: account.id, profile: account.profile)
        RiderStorage.mock(rider).remove()
        return rider
    }

    /// The mock Mac with this trainer in place of its own.
    private func device(_ trainer: MockTrainer) -> SharedDevice {
        let base = SharedDevice.mock(signedIn: true, riders: 1)
        return SharedDevice(auth: base.auth, api: base.api, catalog: base.catalog, trainer: trainer, shifters: base.shifters,
                            fan: base.fan, weather: base.weather, placeSearch: base.placeSearch, isMock: true)
    }

    private func ride(_ app: AppSession, route id: String, seconds: Int) throws -> ZephyrRideSession {
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: id)))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        try #require(app.trainer as? MockTrainer).simulate(power: 250)
        ride.start()
        tick(ride, seconds: seconds)
        return ride
    }

    private func tick(_ ride: ZephyrRideSession, seconds: Int) {
        let start = Date.now
        for k in 1...(seconds * 10) { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
    }

    @Test func roadFeelsStrengthIsTheRidersAndOffSendsNone() throws {
        let rider = sam()
        let trainer = MockTrainer(connected: true, roadFeel: true)
        let app = AppSession.mock(rider: rider, device: device(trainer))
        #expect(app.trainerFeel.roadFeel && app.trainerFeel.roadFeelStrength == 1, "on at the standard strength")
        app.setRoadFeel(true, strength: 0.5)
        #expect(ZephyrPreferences.trainerFeel(in: app.preferences).roadFeelStrength == 0.5, "kept for the rider's rides")
        // Polder Classic starts on bricks.
        let ride = try ride(app, route: "polder-classic", seconds: 6)
        #expect(ride.surface == .bricks)
        // Bricks peak at 20%: half strength holds them at 10% or less, never off.
        #expect(trainer.roadFeel.surface == .bricks && (5...10).contains(trainer.roadFeel.intensity), "\(trainer.roadFeel)")
        app.setRoadFeel(false, strength: 0.5)
        tick(ride, seconds: 1)
        #expect(trainer.roadFeel.isOff, "off from the card mid-ride")
        #expect(!ZephyrPreferences.trainerFeel(in: app.preferences).roadFeel)
        ride.finish()
        RiderStorage.mock(rider).remove()
    }

    @Test func theTrainerAndARidersSensorsConnectAgainAtTheNextLaunch() throws {
        let suite = "dev.houwert.zephyr.test.trainer-memory"
        let mac = try #require(UserDefaults(suiteName: suite))
        mac.removePersistentDomain(forName: suite)
        defer { mac.removePersistentDomain(forName: suite) }
        let rider = sam()
        // First launch: the rider pairs the trainer, their power meter and cadence sensor.
        let first = MockTrainer(memory: mac)
        let launch = AppSession.mock(rider: rider, device: device(first))
        first.connect(MockTrainer.kickr)
        first.connect(MockTrainer.powerMeter)
        first.connect(MockTrainer.cadence)
        #expect(Set(launch.savedSensors.map(\.kind)) == [.powerMeter, .cadence])
        // Next launch: they come back on their own.
        let next = MockTrainer(memory: mac)
        let relaunch = AppSession.mock(rider: rider, device: device(next))
        #expect(next.state == .idle)
        relaunch.reconnectRememberedDevices()
        #expect(next.state == .connected(MockTrainer.kickr.name))
        #expect(next.connectedPowerMeter == MockTrainer.powerMeter.name && next.connectedCadence == MockTrainer.cadence.name)
        // Disconnect forgets them: the launch after connects nothing.
        next.disconnect()
        let last = MockTrainer(memory: mac)
        AppSession.mock(rider: rider, device: device(last)).reconnectRememberedDevices()
        #expect(last.state == .idle && last.connectedPowerMeter == nil)
        // The mock without a rider never writes the real app's settings.
        #expect(AppSession.mock().sensorMemory == nil)
        RiderStorage.mock(rider).remove()
    }

    /// The mock answers a ride-second later; other suites can keep the main actor busy, so wait up to 20 s.
    private func settled(_ trainer: MockTrainer) async throws {
        for _ in 0..<200 where trainer.calibration == .running { try await Task.sleep(for: .milliseconds(100)) }
    }

    @Test func calibrateRunsTheMetersZeroOffsetAndShowsTheResult() async throws {
        let trainer = MockTrainer(connected: true, sensors: true)
        #expect(trainer.calibration == nil)
        #expect(PowerMeterCalibrationRow.message(nil).hasPrefix("Calibrate before you ride"))
        trainer.calibratePowerMeter()
        #expect(trainer.calibration == .running)
        try await settled(trainer)
        #expect(trainer.calibration == .done(offset: MockTrainer.calibrationOffset))
        #expect(PowerMeterCalibrationRow.message(trainer.calibration) == "Calibrated. Zero offset 812.")
        // A meter that stopped sending never answers.
        trainer.meterSends = false
        trainer.calibratePowerMeter()
        try await settled(trainer)
        #expect(trainer.calibration == .failed(.timedOut))
        try await render(trainer)
    }

    @Test func aShiftBuzzesTheZwiftPlayAndAKeyFromARemoteShifts() throws {
        let app = AppSession.mock()
        let ride = try ride(app, route: "polder-loop", seconds: 1)
        ride.setFeel(TrainerFeel(virtualShifting: true), keep: false)
        tick(ride, seconds: 2)
        // Set key, then the remote's volume-up: bound, not shifted.
        app.shifters.captureKey(for: .shiftUp)
        app.shifters.pressKey(.media(.volumeUp))
        #expect(app.shifters.capturingKey == nil && app.shifters.bindings.action(for: .media(.volumeUp)) == .shiftUp)
        #expect(ride.gears.gear == VirtualGears.neutral)
        app.shifters.pressKey(.media(.volumeUp))
        #expect(ride.gears.gear == VirtualGears.neutral + 1, "the bound key shifts")
        app.shifters.pressKey(.key(0x04))
        #expect(ride.gears.gear == VirtualGears.neutral + 1, "an unbound key does nothing")
        app.shifters.press(.leftShoulder)
        #expect(app.shifters.zwift.buzzes == [true, false], "each gear change asks the Play to buzz")
        // At the top gear nothing changes, so nothing buzzes.
        for _ in 0..<VirtualGears.count { ride.shift(up: true) }
        let buzzes = app.shifters.zwift.buzzes.count
        ride.shift(up: true)
        #expect(app.shifters.zwift.buzzes.count == buzzes)
        // A volume button arrives on the Mac as an NX media key, down then up.
        #expect(HardwareShifters.mediaKey(subtype: 8, data1: 0x0000_0A00) == .media(.volumeUp))
        #expect(HardwareShifters.mediaKey(subtype: 8, data1: 0x0001_0B00) == nil, "released")
        #expect(HardwareShifters.mediaKey(subtype: 7, data1: 0x0000_0A00) == nil)
        ride.finish()
    }

    /// The trainer card with road feel, sensors and a calibration done, as Settings shows it.
    private func render(_ meter: MockTrainer) async throws {
        let neo = MockTrainer(connected: true, sensors: true, roadFeel: true)
        neo.calibratePowerMeter()
        try await settled(neo)
        let view = ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                TrainerPairingView(trainer: neo, roadFeel: TrainerFeel(roadFeelStrength: 1.25))
                TrainerPairingView(trainer: meter)
                ShifterSettingsView(shifters: {
                    let shifters = HardwareShifters(defaults: nil)
                    shifters.bind(.shiftUp, toKey: .media(.volumeUp))
                    return shifters
                }())
            }
            .padding()
        }
        .background(Theme.background)
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: 520, height: 1700)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(1.5))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: "trainer-card", in: "devices")
    }
}
