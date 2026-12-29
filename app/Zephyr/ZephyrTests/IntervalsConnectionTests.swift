import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// intervals.icu: rides go up through the Worker; the coming week goes on its calendar only when the rider opts in.
@MainActor
struct IntervalsConnectionTests {
    private func store(defaults: UserDefaults? = nil) -> (ConnectionsStore, MockConnection) {
        let training = TrainingStore(store: MemoryLocalStore(LocalSnapshot(
            profile: Fixtures.athlete, onboarded: true, plan: nil, activities: Fixtures.activities(), changes: [:])))
        let intervals = MockConnection(.intervals)
        let providers: [ProviderConnection] = [MockConnection(.garmin), intervals]
        return (ConnectionsStore(providers: providers, training: training, defaults: defaults), intervals)
    }

    @Test func thePlanGoesOnTheCalendarOnlyWhenTheRiderOptsIn() async throws {
        let (connections, intervals) = store()
        let rides = connections.upcomingRides(indoorOnly: false)
        try #require(!rides.isEmpty)
        await connections.sendUpcomingWorkouts()
        #expect(intervals.sent.isEmpty && intervals.calendar.isEmpty)

        await connections.setPushesPlan(true, to: .intervals)
        let window = ConnectionsStore.calendarWindow()
        let inWindow = rides.filter { $0.0.date <= window.to }
        #expect(Set(intervals.calendar.keys) == Set(inWindow.map(\.0.id)))
        #expect(connections.lastCalendarSync[.intervals] != nil)
        #expect(connections.message?.hasPrefix("Put ") == true)
    }

    @Test func turningItOffTakesZephyrsWorkoutsBackOff() async {
        let (connections, intervals) = store()
        await connections.setPushesPlan(true, to: .intervals)
        await connections.setPushesPlan(false, to: .intervals)
        #expect(intervals.calendar.isEmpty)
        #expect(!connections.pushesPlan(to: .intervals))
    }

    @Test func anUnchangedWeekIsNotSentAgain() async throws {
        let (connections, _) = store()
        await connections.setPushesPlan(true, to: .intervals)
        let first = try #require(connections.lastCalendarSync[.intervals])
        await connections.syncCalendars()
        #expect(connections.lastCalendarSync[.intervals] == first)
        // Send the next 7 days always syncs again.
        await connections.sendUpcomingWorkouts()
        #expect(try #require(connections.lastCalendarSync[.intervals]) >= first)
    }

    @Test func theOptInIsKeptPerRider() async throws {
        let suite = "zephyr-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let (connections, _) = store(defaults: defaults)
        await connections.setPushesPlan(true, to: .intervals)
        #expect(store(defaults: defaults).0.pushesPlan(to: .intervals))
        #expect(!store().0.pushesPlan(to: .intervals))
    }

    @Test func intervalsIsOnTheMockConnectionsScreen() {
        let app = AppSession.mock()
        #expect(app.connections.provider(.intervals)?.status.isConnected == false)
    }

    @Test func cardStatesRender() async throws {
        let connected = MockConnection(.intervals)
        let cards: [(String, ProviderCard)] = [
            ("not-connected", ProviderCard(provider: MockConnection(.intervals, connected: false), isConnecting: false, lastDelivery: nil,
                                           connect: {}, disconnect: {})),
            ("connecting", ProviderCard(provider: MockConnection(.intervals, connected: false), isConnecting: true, lastDelivery: nil,
                                        connect: {}, disconnect: {})),
            ("connected-plan-off", ProviderCard(provider: connected, isConnecting: false, lastDelivery: nil, pushesPlan: .constant(false),
                                                connect: {}, disconnect: {})),
            ("connected-plan-on", ProviderCard(provider: connected, isConnecting: false, lastDelivery: nil, pushesPlan: .constant(true),
                                               lastCalendarSync: .now.addingTimeInterval(-120), connect: {}, disconnect: {}))
        ]
        for (name, card) in cards {
            for scheme in [ColorScheme.light, .dark] {
                let content = card.frame(width: 560).padding().background(Theme.background).environment(\.colorScheme, scheme)
                try SnapshotWriter.save(try #require(Self.render(content)), name: "intervals-\(name)-\(scheme == .light ? "light" : "dark")",
                                        in: "connections")
            }
        }
    }

    /// Through a hosting view on the Mac, so the switch and spinner draw (ImageRenderer leaves platform controls out).
    private static func render(_ view: some View) -> CGImage? {
        #if os(macOS)
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
        #else
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.cgImage
        #endif
    }
}
