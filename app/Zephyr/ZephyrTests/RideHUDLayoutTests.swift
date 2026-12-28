import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The ride's two layouts: Simple's averages from the ride so far, Advanced's graph of it, and the setting both read.
@MainActor
struct RideHUDLayoutTests {
    @Test func averagesCountEverySecondOfPowerAndSkipASilentStrap() {
        var recorder = RideRecorder()
        for k in 0..<100 { recorder.record(power: k < 50 ? 200 : 0, heartRate: k < 20 ? 0 : 140, cadence: k < 50 ? 90 : 0) }
        let averages = RideAverages(recorder: recorder, ridden: 1000)
        #expect(averages.power == 100 && averages.heartRate == 140 && averages.cadence == 90)
        #expect(abs((averages.speed ?? 0) - 36) < 0.001)
        #expect(RideAverages(recorder: RideRecorder(), ridden: 0) == RideAverages(power: nil, heartRate: nil, cadence: nil, speed: nil))
    }

    @Test func theRideSoFarFeedsTheGraphAndAdvancedStaysTheDefault() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 210)
        ride.start()
        let start = Date.now
        for k in 1...(90 * 20) { ride.tick(dt: 0.05, now: start.addingTimeInterval(Double(k) * 0.05)) }
        let streams = ride.streamsSoFar
        #expect(streams.time.count == ride.recorder.seconds && streams.power == ride.recorder.power && streams.altitude?.count == streams.time.count)
        #expect((ride.averages.power ?? 0) > 150 && (ride.averages.speed ?? 0) > 20)
        #expect(RideHUDLayout.standard == .advanced && RideHUDLayout.simple.toggled == .advanced && RideHUDLayout(rawValue: "simple") == .simple)
    }
}
