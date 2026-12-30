import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Connected workout destinations follow the plan: a replan sends only the rides it changed.
@MainActor
struct AutoSendTests {
    @Test func aReplanSendsTheChangedWorkoutsToConnectedDestinations() async throws {
        let app = AppSession.mock()
        let garmin = try #require(app.connections.provider(.garmin) as? MockConnection)
        await app.connections.sendChangedWorkouts()
        let week = garmin.sent
        #expect(!week.isEmpty, "a destination that never had the week gets it")
        await app.connections.sendChangedWorkouts()
        #expect(garmin.sent.count == week.count, "an unchanged plan sends nothing")

        // Move a coming ride a day later, as a replan or a drag would.
        let today = Calendar.training.startOfDay(for: .now)
        let ride = try #require(app.connections.upcomingRides(indoorOnly: false).map(\.0).first { $0.date > today })
        var plannedWeek = try #require(app.training.week(containing: ride))
        let index = try #require(plannedWeek.sessions.firstIndex { $0.id == ride.id })
        let otherTemplate = try #require(WorkoutLibrary.all.first { $0.id != ride.kind.templateID && $0.category == .endurance })
        plannedWeek.sessions[index].kind = .ride(templateID: otherTemplate.id, variant: ride.kind.variant ?? .outdoor)
        await app.training.restore([plannedWeek])
        await app.handle(.refreshWeather)
        let resent = garmin.sent.dropFirst(week.count)
        #expect(resent.map(\.id) == [ride.id], "only the changed ride goes again")
        #expect(resent.first?.name == otherTemplate.name)
        #expect(app.connections.lastDelivery[.garmin] != nil)
    }

    @Test func disconnectedDestinationsAndCalendarsAreLeftToTheirOwnRules() async throws {
        let app = AppSession.mock()
        let zwift = try #require(app.connections.provider(.zwift) as? MockConnection)
        let intervals = try #require(app.connections.provider(.intervals) as? MockConnection)
        await app.connections.sendChangedWorkouts()
        #expect(zwift.sent.isEmpty, "not connected")
        #expect(intervals.sent.isEmpty, "the calendar goes only when the rider opts in")
    }

    @Test func theLedgerIsTheRidersAndSurvivesARelaunch() async throws {
        let suite = "autosend-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppSession.mock()
        let garmin = MockConnection(.garmin)
        let first = ConnectionsStore(providers: [garmin], training: app.training, defaults: defaults)
        await first.sendChangedWorkouts()
        let sent = garmin.sent.count
        #expect(sent > 0)
        let again = ConnectionsStore(providers: [garmin], training: app.training, defaults: defaults)
        await again.sendChangedWorkouts()
        #expect(garmin.sent.count == sent, "nothing goes twice after a relaunch")
    }
}
