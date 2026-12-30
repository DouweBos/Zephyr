import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// A free ride carries on where the last one ended; Market Square stays one click away.
@MainActor
struct FreeRideStartTests {
    @Test func aFreeRideStartsWhereTheLastOneEndedWithMarketSquareAsAnOption() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        #expect(app.freeRideMemory.last == nil)
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let first = try #require(app.zephyrRide)
        #expect(first.ridden == 0 && first.distance == 0)
        first.worldLoading(.ready)
        trainer.simulate(power: 260)
        first.start()
        var clock = Date.now
        for _ in 0..<3_000 {
            clock = clock.addingTimeInterval(0.1)
            first.tick(dt: 0.1)
        }
        let ended = first.route.point(at: first.distance)
        first.finish()
        let spot = try #require(app.freeRideMemory.last)
        #expect(spot.roadName() != nil)

        // The next free ride starts at that same point on the island.
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let next = try #require(app.zephyrRide)
        let start = next.route.point(at: next.distance)
        #expect(hypot(start.x - ended.x, start.y - ended.y) < 15)

        // Market Square, asked for, starts at the foot of Market Lane.
        app.startZephyrRide(route: AppSession.freeRideStart.route, fromMarketSquare: true)
        let market = try #require(app.zephyrRide)
        let square = try #require(EngineFreeRide.marketSquare)
        #expect(market.distance == 0 && market.freeRide?.traversals == [Traversal(road: square.road, forward: square.forward)])
    }
}
