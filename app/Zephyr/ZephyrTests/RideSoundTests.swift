import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct RideSoundTests {
    private func scratchDefaults() throws -> UserDefaults {
        let name = "RideSoundTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func muteGoesBackToWhatPlayedAndIsRememberedForTheNextRide() throws {
        let defaults = try scratchDefaults()
        let conditions = RideConditions(defaults: defaults)
        #expect(conditions.sound == .on && conditions.soundNote == nil)
        conditions.setSound(.chimesOnly)
        conditions.toggleMute()
        #expect(conditions.isMuted && conditions.soundNote == "Sound off")
        #expect(RideConditions(defaults: defaults).sound == .off)
        conditions.toggleMute()
        #expect(conditions.sound == .chimesOnly && conditions.soundNote == "Sound on")
        #expect(RideConditions(defaults: defaults).sound == .chimesOnly)
        // A ride that starts muted unmutes to everything.
        let next = RideConditions(defaults: defaults)
        next.setSound(.off)
        let muted = RideConditions(defaults: defaults)
        muted.toggleMute()
        #expect(muted.sound == .on)
    }

    @Test func aRideCanStartMutedAndUnmutesToTheSoundLastChosen() throws {
        let defaults = try scratchDefaults()
        RideConditions(defaults: defaults).setSound(.chimesOnly)
        let ride = RideConditions(defaults: defaults, startsMuted: true)
        #expect(ride.isMuted)
        // Starting muted leaves the rider's own choice alone for rides that don't.
        #expect(RideConditions(defaults: defaults).sound == .chimesOnly)
        ride.toggleMute()
        #expect(ride.sound == .chimesOnly)
    }

    @Test func theMenuAndMGoThroughHandleAndMuteTheRide() async throws {
        let app = AppSession.mock()
        let route = try #require(EngineRoutes.route(id: "polder-loop"))
        await app.handle(.toggleRideSound)
        app.startZephyrRide(route: route)
        let ride = try #require(app.zephyrRide)
        let before = ride.conditions.sound
        await app.handle(.toggleRideSound)
        #expect(ride.conditions.isMuted != (before == .off))
        await app.handle(.toggleRideSound)
        #expect(ride.conditions.sound == before)
    }
}
