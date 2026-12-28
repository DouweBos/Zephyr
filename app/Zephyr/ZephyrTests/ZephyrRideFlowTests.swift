import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Zephyr Ride's flows as a rider meets them in the app: tests ridden in the world, a rest day's ride, the dev script.
@MainActor
struct ZephyrRideFlowTests {
    @Test func aRestDaysRideAnywayOpensZephyrRideWhereTheWorldRenders() {
        let app = AppSession.mock()
        app.rideAnyway()
        #expect(app.selectedTab == .zephyrRide)
        #expect(app.ride == nil && app.zephyrRideWorkout == nil)
    }

    @Test func aRideScriptPlaysItsStepsInOrderOnceTheyreDue() {
        var script = RideScript("30 workout today; 600 free; 900 partner tempo; 1200 end; fit /tmp/ride.fit; done; 5 nonsense")
        #expect(script.due(at: 29).isEmpty)
        #expect(script.due(at: 30) == [.workout("today")])
        #expect(script.due(at: 899) == [.freeRide])
        #expect(script.due(at: 5000) == [.partner(.tempo), .end, .fit(URL(fileURLWithPath: "/tmp/ride.fit")), .done])
        #expect(script.isEmpty)
    }
}
