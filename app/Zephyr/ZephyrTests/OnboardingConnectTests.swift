import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Onboarding offers Strava before the first plan, and Health beside it where Health exists.
@MainActor
struct OnboardingConnectTests {
    private func step(_ app: AppSession) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) { OnboardingConnectStep() }.padding(Theme.Spacing.xl)
        }
        .environment(app)
    }

    @Test func stravaIsOfferedRightBeforeThePlanIsBuilt() {
        let order = OnboardingView.Step.order
        let connect = order.firstIndex(of: .connect)
        #expect(connect != nil)
        #expect(connect.map { $0 > (order.firstIndex(of: .rider) ?? 0) } == true)
        #if os(macOS)
        #expect(order.last == .coach, "only the optional Claude step sits between it and Build my plan")
        #else
        #expect(order.last == .connect)
        #endif
    }

    @Test func connectingStravaBeforeThePlanImportsRidesFirst() async throws {
        let app = AppSession.mock(onboarded: false)
        await app.connections.disconnect(.strava)
        #expect(app.connections.provider(.strava)?.status.isConnected == false)
        try BatchSnapshots.render(step(app), name: "onboarding-connect", size: CGSize(width: 560, height: 520))
        let rides = app.training.activities.count
        let url = try #require(await app.connections.authorizationURL(for: .strava))
        await app.connections.handleCallback(url)
        #expect(app.connections.provider(.strava)?.status.isConnected == true)
        #expect(app.training.activities.count > rides, "the import ran before Build my plan")
        try BatchSnapshots.render(step(app), name: "onboarding-connect-connected", size: CGSize(width: 560, height: 520))
        await app.completeOnboarding(AthleteProfile())
        #expect(app.training.onboarded)
    }

    @Test func whereYouRideIsAskedBeforeTheRiderAndKeptToAbout10Km() async throws {
        let order = OnboardingView.Step.order
        #expect(try #require(order.firstIndex(of: .area)) == #require(order.firstIndex(of: .rider)) - 1)
        let backend = BackendApp(onboarded: false)
        let found = await backend.app.training.places(named: "Huy")
        let huy = try #require(found.first)
        #expect(huy.line == "Huy, Wallonia, Belgium")
        await backend.app.completeOnboarding(AthleteProfile(), area: TrainingArea(latitude: 50.5186, longitude: 5.2397, name: huy.name))
        struct Profile: Decodable {
            struct Fields: Decodable {
                struct Area: Decodable { var value: TrainingArea? }
                var trainingArea: Area?
            }
            var fields: Fields
        }
        let area = try #require(try backend.transport.get("api/profile", as: Profile.self).fields.trainingArea?.value)
        #expect(area == TrainingArea(latitude: 50.5, longitude: 5.2, name: "Huy"))
    }

    @Test func healthIsOfferedBesideStravaWhereHealthExists() async throws {
        let app = AppSession.mock(onboarded: false)
        // The mock offers Health on both platforms; on a real Mac `isAvailable` is false and the card isn't shown.
        #expect(app.health.isAvailable && !app.health.isEnabled)
        await app.health.setEnabled(true)
        #expect(app.health.isEnabled)
        try BatchSnapshots.render(step(app), name: "onboarding-connect-health-on", size: CGSize(width: 560, height: 520),
                                  scheme: .dark)
    }
}
