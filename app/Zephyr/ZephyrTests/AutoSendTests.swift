import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Connected workout destinations follow the plan: after any client's replan the backend sends only the rides it changed.
@MainActor
struct AutoSendTests {
    @Test func aReplanSendsTheChangedWorkoutsToConnectedDestinations() async throws {
        let backend = await BackendApp().loaded()
        let app = backend.app
        #expect(app.connections.autoSend, "on for a new account")
        await app.connections.sendUpcomingWorkouts()
        let ride = try #require(app.training.plan.weeks.flatMap(\.sessions).first {
            $0.kind.isRide && $0.status == .planned && $0.rideTemplate?.test == nil
                && $0.date > Calendar.training.startOfDay(for: .now)
                && $0.date < Date.now.addingTimeInterval(5 * 86_400)
        })
        let before = try backend.sent(to: .garmin).count
        _ = await app.training.shuffle(ride)
        let after = try backend.sent(to: .garmin)
        #expect(after.count == before + 1, "a replan sends what it changed")
        #expect(after.last?.ids == [ride.id], "only the changed ride goes")
        await app.connections.refreshDelivery()
        #expect(app.connections.lastDelivery(.garmin) != nil)
    }

    @Test func autoSendIsTheAccountsSettingAndOffSendsNothing() async throws {
        let backend = await BackendApp().loaded()
        let app = backend.app
        await app.connections.setAutoSend(false)
        #expect(!app.connections.autoSend)
        let ride = try #require(app.training.plan.weeks.flatMap(\.sessions).first {
            $0.kind.isRide && $0.status == .planned && $0.rideTemplate?.test == nil
                && $0.date > Calendar.training.startOfDay(for: .now)
                && $0.date < Date.now.addingTimeInterval(5 * 86_400)
        })
        let before = try backend.sent(to: .garmin).count
        _ = await app.training.shuffle(ride)
        #expect(try backend.sent(to: .garmin).count == before)
        // Another device of the same account reads the same setting.
        let other = ConnectionsStore(providers: app.connections.providers, training: app.training)
        await other.refreshDelivery()
        #expect(!other.autoSend)
    }

    @Test func disconnectedDestinationsAndCalendarsAreLeftToTheirOwnRules() async throws {
        let backend = await BackendApp().loaded()
        await backend.app.connections.sendUpcomingWorkouts()
        #expect(try backend.sent(to: .zwift).isEmpty, "not connected")
        #expect(try backend.sent(to: .intervals, "calendar").isEmpty, "the calendar goes only when the rider opts in")
        #expect(try !backend.sent(to: .garmin).isEmpty)
    }
}
