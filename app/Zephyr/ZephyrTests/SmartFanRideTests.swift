import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The smart fan in a ride: it follows the ride's speed, goes low on a pause and off at the end; each rider keeps their
/// own mode and curves; the companion and a ride script change it.
@MainActor
struct SmartFanRideTests {
    private func riding(_ app: AppSession, seconds: Int, clock: inout Date) throws {
        let trainer = try #require(app.trainer as? MockTrainer)
        let ride = try #require(app.zephyrRide)
        for _ in 0..<seconds {
            trainer.step()
            trainer.step()
            for _ in 0..<10 {
                clock = clock.addingTimeInterval(0.1)
                ride.tick(dt: 0.1, now: clock)
            }
        }
    }

    private func startRide() throws -> (AppSession, MockFan) {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        trainer.connect(MockTrainer.kickr)
        let fan = try #require(app.fan.device as? MockFan)
        fan.connect(MockFan.headwind)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-ring")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        return (app, fan)
    }

    @Test func theFanFollowsSpeedGoesLowOnAPauseAndOffAtTheEnd() throws {
        let (app, fan) = try startRide()
        let ride = try #require(app.zephyrRide)
        var clock = Date.now
        try riding(app, seconds: 40, clock: &clock)
        let riding = try #require(fan.percent)
        let expected = FanSettings.standard.percent(speedKph: ride.speed * 3.6)
        #expect(riding > 0 && abs(riding - expected) <= FanDirector.deadbandPercent, "\(riding)% at \(ride.speed * 3.6) km/h")
        #expect(fan.history.count < 15, "smoothed: \(fan.history)")
        ride.togglePause()
        #expect(fan.percent == FanSettings.standard.pausePercent)
        ride.togglePause()
        try self.riding(app, seconds: 5, clock: &clock)
        #expect((fan.percent ?? 0) > FanSettings.standard.pausePercent, "back up after the pause")
        ride.finish()
        #expect(fan.percent == 0 && fan.history.last == 0)
    }

    @Test func eachRiderKeepsTheirOwnFanSettingsAndTheFanIsTheMacs() throws {
        let suite = "dev.houwert.zephyr.tests.fan.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let device = MockFan(connected: true)
        let sam = FanStore(device: device, defaults: defaults)
        sam.setFixedPercent(75)
        #expect(FanStore(device: device, defaults: defaults).settings.mode == .fixed)
        #expect(FanStore(device: device, defaults: defaults).settings.fixedPercent == 75)
        let alex = FanStore(device: device, defaults: nil)
        #expect(alex.settings == .standard && alex.device === sam.device)
        // A ride script's change is for that ride only.
        sam.setMode(.heartRate, keep: false)
        #expect(FanStore(device: device, defaults: defaults).settings.mode == .fixed)
    }

    @Test func theCompanionSeesAndChangesTheFan() throws {
        let (app, fan) = try startRide()
        let ride = try #require(app.zephyrRide)
        #expect(ride.remoteStatus.fanMode == .speed)
        ride.perform(.fanMode(.off))
        var clock = Date.now
        try riding(app, seconds: 2, clock: &clock)
        #expect(app.fan.settings.mode == .off && fan.percent == 0 && ride.remoteStatus.fanMode == .off)
        fan.disconnect()
        #expect(ride.remoteStatus.fanMode == nil, "no fan, no fan menu")
    }

    @Test func aRideScriptSetsTheFan() {
        var script = RideScript("10 fan hr; 20 fan 60; 30 fan off; 40 fan speed; 50 fan sideways")
        #expect(script.due(at: 60) == [.fan(.heartRate, percent: nil), .fan(.fixed, percent: 60), .fan(.off, percent: nil),
                                       .fan(.speed, percent: nil)])
    }

    /// A ride script's fan steps ridden through, the mock fan's writes kept beside the ride second and speed in
    /// `build/snapshots/fan/fan-log.txt` (the same writes go to `log stream`, category MockFan).
    @Test func aScriptedRideWritesTheFanOnlyWhenItShouldChange() throws {
        let (app, fan) = try startRide()
        let ride = try #require(app.zephyrRide)
        let trainer = try #require(app.trainer as? MockTrainer)
        var clock = Date.now, lines: [String] = [], seen = 0
        let steps: [(Int, String, () -> Void)] = [
            (0, "speed", {}),
            (90, "watts 320", { trainer.baseWatts = 320 }),
            (180, "watts 120", { trainer.baseWatts = 120 }),
            (300, "fan hr", { app.fan.setMode(.heartRate, keep: false) }),
            (420, "fan 60", { var settings = app.fan.settings; settings.mode = .fixed; settings.fixedPercent = 60
                app.fan.setSettings(settings, keep: false) }),
            (480, "fan speed", { app.fan.setMode(.speed, keep: false) }),
            (540, "pause", { ride.togglePause() }),
            (541, "resume", { ride.togglePause() }),
            (600, "end", { ride.finish() })
        ]
        for (index, step) in steps.enumerated() {
            step.2()
            lines.append(String(format: "%4d s  -- %@", ride.recorder.seconds, step.1))
            let until = index + 1 < steps.count ? steps[index + 1].0 : step.0
            repeat {
                for percent in fan.history.dropFirst(seen) {
                    lines.append(String(format: "%4d s  fan %@  (%.1f km/h, %d bpm)", ride.recorder.seconds,
                                        percent > 0 ? "\(percent)%" : "off", ride.speed * 3.6, Int(trainer.metrics.heartRate ?? 0)))
                }
                seen = fan.history.count
                guard ride.phase == .riding, !ride.isPaused, ride.recorder.seconds < until else { break }
                try riding(app, seconds: 1, clock: &clock)
            } while true
        }
        #expect(fan.history.last == 0)
        #expect(fan.history.count < 40, "\(fan.history.count) writes in a 10-minute ride")
        let folder = SnapshotWriter.folder.deletingLastPathComponent().appendingPathComponent("fan")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try lines.joined(separator: "\n").write(to: folder.appendingPathComponent("fan-log.txt"), atomically: true, encoding: .utf8)
    }

    @Test func snapshotsTheFanInDevicesAndTheRideControls() throws {
        let fan = FanStore(device: MockFan(connected: true), defaults: nil)
        fan.device.setPercent(45)
        try render(VStack { FanPairingView(fan: fan) }.padding().background(Theme.background), name: "fan-devices",
                   size: CGSize(width: 480, height: 560))
        var settings = FanSettings.standard
        settings.mode = .heartRate
        fan.setSettings(settings)
        try render(VStack { FanPairingView(fan: fan) }.padding().background(Theme.background), name: "fan-devices-heart-rate",
                   size: CGSize(width: 480, height: 640))
        let (app, _) = try startRide()
        let ride = try #require(app.zephyrRide)
        try render(RideControls(ride: ride, showsWorkouts: .constant(false), isFullScreen: false).environment(app)
            .padding().background(Theme.World.sky), name: "fan-ride-controls", size: CGSize(width: 1100, height: 120))
        try render(HStack { RideFanMenu(fan: app.fan) }.padding().glass(in: Capsule()).padding().background(Theme.World.sky),
                   name: "fan-ride-control", size: CGSize(width: 120, height: 120))
    }

    private func render(_ view: some View, name: String, size: CGSize) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light).environment(\.glassAsMaterial, true))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "fan")
    }
}
