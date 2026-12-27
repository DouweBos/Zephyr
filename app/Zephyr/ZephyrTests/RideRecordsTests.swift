import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The ride summary names the power bests a ride set against every earlier ride.
@MainActor
struct RideRecordsTests {
    @Test func aHardMinuteSetsNewBestsOnTheSummaryAndAnEasyRideNone() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        func ride(_ power: (Int) -> Double, seconds: Int) throws {
            app.startZephyrRide(route: AppSession.freeRideStart.route)
            let ride = try #require(app.zephyrRide)
            ride.worldLoading(.ready)
            ride.start()
            var clock = Date.now
            for second in 0..<seconds {
                trainer.simulate(power: power(second))
                for _ in 0..<10 {
                    clock = clock.addingTimeInterval(0.1)
                    ride.tick(dt: 0.1, now: clock)
                }
            }
            ride.finish()
            app.closeZephyrRide()
        }
        try ride({ $0 >= 20 && $0 < 90 ? 1400 : 150 }, seconds: 150)
        let seconds = Set(app.lastRideRecords.map(\.seconds))
        #expect(seconds.isSuperset(of: [5, 60]))
        #expect(app.lastRideRecords.allSatisfy { $0.watts > $0.previous })

        try ride({ _ in 120 }, seconds: 90)
        #expect(app.lastRideRecords.isEmpty)
    }

    @Test func theNewBestsRender() throws {
        let row = RideRecordsRow(records: [PowerRecord(seconds: 5, watts: 912, previous: 880),
                                           PowerRecord(seconds: 60, watts: 486, previous: 471)])
            .padding().frame(width: 480, height: 140, alignment: .topLeading).background(Theme.World.sky)
        try RideFeatureSnapshotTests.render(row, name: "ride-new-bests", size: CGSize(width: 480, height: 140))
    }
}
