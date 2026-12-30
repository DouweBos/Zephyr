import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// intervals.icu: rides go up through the backend; the coming week goes on its calendar only when the rider opts in, an
/// account setting the backend keeps in step after every replan.
@MainActor
struct IntervalsConnectionTests {
    /// intervals.icu connected through its callback, as the rider would.
    private func connected() async throws -> BackendApp {
        let backend = await BackendApp().loaded()
        let url = try #require(await backend.connections.authorizationURL(for: .intervals))
        await backend.connections.handleCallback(url)
        backend.connections.declinePastRides()
        return backend
    }

    @Test func thePlanGoesOnTheCalendarOnlyWhenTheRiderOptsIn() async throws {
        let backend = try await connected()
        let connections = backend.connections
        await connections.sendUpcomingWorkouts()
        #expect(try backend.sent(to: .intervals, "calendar").isEmpty && backend.sent(to: .intervals).isEmpty)

        await connections.setPushesPlan(true, to: .intervals)
        let put = try #require(try backend.sent(to: .intervals, "calendar").last)
        #expect(!put.ids.isEmpty)
        #expect(connections.lastCalendarSync(.intervals) != nil)
        #expect(connections.message?.hasPrefix("Put ") == true)
    }

    @Test func keepMyPlanStartsOffOnceConnected() async throws {
        let backend = try await connected()
        #expect(backend.connections.provider(.intervals)?.status.isConnected == true)
        #expect(!backend.connections.pushesPlan(to: .intervals))
    }

    @Test func connectingOffersTheLast90DaysOfRidesOnce() async throws {
        let backend = await BackendApp().loaded()
        let connections = backend.connections
        let url = try #require(await connections.authorizationURL(for: .intervals))
        await connections.handleCallback(url)
        #expect(connections.pastRidesOffer == .intervals)
        await connections.uploadPastRides()
        #expect(connections.pastRidesOffer == nil)
        #expect(connections.message?.contains("from the last 90 days") == true)

        // Reconnecting, or the same account on another device, isn't asked again.
        await connections.disconnect(.intervals)
        await connections.handleCallback(url)
        #expect(connections.pastRidesOffer == nil)
        let other = ConnectionsStore(providers: connections.providers, training: backend.app.training)
        await other.handleCallback(url)
        #expect(other.pastRidesOffer == nil)
    }

    @Test func notNowSendsNothing() async throws {
        let backend = await BackendApp().loaded()
        let connections = backend.connections
        await connections.handleCallback(try #require(await connections.authorizationURL(for: .intervals)))
        connections.declinePastRides()
        #expect(connections.pastRidesOffer == nil)
        #expect(try backend.sent(to: .intervals, "upload").isEmpty)
        await connections.handleCallback(try #require(await connections.authorizationURL(for: .zwift)))
        #expect(connections.pastRidesOffer == nil, "only intervals.icu is offered past rides")
    }

    @Test func turningItOffTakesZephyrsWorkoutsBackOff() async throws {
        let backend = try await connected()
        await backend.connections.setPushesPlan(true, to: .intervals)
        #expect(backend.connections.pushesPlan(to: .intervals))
        await backend.connections.setPushesPlan(false, to: .intervals)
        #expect(!backend.connections.pushesPlan(to: .intervals))
        #expect(backend.connections.message == "Took Zephyr's workouts off intervals.icu.")
    }

    @Test func theCalendarFollowsAReplanFromAnyClient() async throws {
        let backend = try await connected()
        let app = backend.app
        await backend.connections.setPushesPlan(true, to: .intervals)
        let synced = try backend.sent(to: .intervals, "calendar").count
        let ride = try #require(app.training.plan.weeks.flatMap(\.sessions).first {
            $0.kind.isRide && $0.status == .planned && $0.rideTemplate?.test == nil
                && $0.date > Calendar.training.startOfDay(for: .now) && $0.date < Date.now.addingTimeInterval(5 * 86_400)
        })
        _ = await app.training.shuffle(ride)
        #expect(try backend.sent(to: .intervals, "calendar").count == synced + 1, "the backend re-syncs a changed week")
        await app.handle(.refreshWeather)
        #expect(try backend.sent(to: .intervals, "calendar").count == synced + 1, "an unchanged week isn't sent again")
    }

    @Test func theOptInIsTheAccountsOnEveryDevice() async throws {
        let backend = try await connected()
        await backend.connections.setPushesPlan(true, to: .intervals)
        let other = ConnectionsStore(providers: backend.connections.providers, training: backend.app.training)
        await other.refreshDelivery()
        #expect(other.pushesPlan(to: .intervals))
    }

    @Test func intervalsIsOnTheMockConnectionsScreen() async {
        let backend = await BackendApp().loaded()
        #expect(backend.connections.provider(.intervals)?.status.isConnected == false)
    }

    @Test func cardStatesRender() async throws {
        let connected = PreviewConnection(.intervals)
        let cards: [(String, ProviderCard)] = [
            ("not-connected", ProviderCard(provider: PreviewConnection(.intervals, connected: false), isConnecting: false, lastDelivery: nil,
                                           connect: {}, disconnect: {})),
            ("connecting", ProviderCard(provider: PreviewConnection(.intervals, connected: false), isConnecting: true, lastDelivery: nil,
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
