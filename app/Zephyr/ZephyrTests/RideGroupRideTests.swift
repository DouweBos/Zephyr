import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// A group ride in Zephyr Ride: the fence off the front and leaving the event.
@MainActor
struct RideGroupRideTests {
    private let event = RideEvent(id: "test-group", kind: .groupRide, name: "Coastal Coffee Ride", start: .now, routeID: "harbour-crit",
                                  laps: 8, band: 1.8...2.3, fieldSize: 16)

    private func ride(_ ride: ZephyrRideSession, watts: Double, seconds: Int, trainer: MockTrainer, clock: inout Date) {
        trainer.simulate(power: watts)
        for _ in 0..<(seconds * 20) {
            clock = clock.addingTimeInterval(0.05)
            ride.tick(dt: 0.05, now: clock)
        }
    }

    @Test func aGroupRideLeftAtTheFenceKeepsItsEventPart() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let planned = try #require(app.plannedRideThisWeek)
        let route = try #require(event.route)
        app.startZephyrRide(route: route, startM: 0, event: event)
        let session = try #require(app.zephyrRide)
        session.worldLoading(.ready)
        session.openPen(seconds: 0, session: planned)
        var clock = Date.now
        let sitIn = 2.05 * app.training.profile.weightKg
        ride(session, watts: sitIn, seconds: 120, trainer: trainer, clock: &clock)
        #expect(session.fence == nil)
        // Off the front: the fence's card, then out of the event.
        var sawFence = false
        for _ in 0..<240 where session.eventLeftSec == nil {
            ride(session, watts: 520, seconds: 1, trainer: trainer, clock: &clock)
            sawFence = sawFence || session.fence != nil
        }
        #expect(sawFence)
        let left = try #require(session.eventLeftSec)
        #expect(session.showsLeftCard && session.fence == nil)
        ride(session, watts: sitIn, seconds: 120, trainer: trainer, clock: &clock)
        session.finish()
        let activity = try #require(session.savedActivity)
        // The event part is kept: its result says you left, a lap closes it, and the plan judges it alone.
        #expect(activity.eventResult?.leftAfterSeconds != nil)
        #expect(activity.laps.count >= 2)
        #expect(activity.plannedSessionID == planned.id)
        let sessionTSS = try #require(activity.sessionTSS)
        #expect(sessionTSS < (activity.tss ?? 0) && left < activity.durationSec)
    }
}
