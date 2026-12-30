import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Anonymous usage data from the app: routed through `handle(_:)` and the session's functions, stopped by opting out,
/// and never sent by the mock.
@MainActor
struct TelemetryAppTests {
    let sink = RecordingTelemetrySink()

    private func app(sharing: Bool = true) -> AppSession {
        let telemetry = TelemetryClient(sink: sink, defaults: nil)
        if sharing { telemetry.setMode(.full) }
        return AppSession.mock(telemetry: telemetry)
    }

    private func sent(_ name: String) -> [RecordingTelemetrySink.Sent] { sink.sent.filter { $0.event == name } }

    @Test func actionsAndScreensAreRoutedThroughTheSession() async {
        let app = app()
        await app.handle(.replanTired)
        app.select(.plan)
        app.openSession(app.training.todaysSessions.first?.id ?? "any")
        #expect(sent("action_performed").map(\.properties) == [["action": .string("replanTired")]])
        #expect(sent("$screen").compactMap { $0.properties["$screen_name"] } == [.string("plan"), .string("session")])
    }

    @Test func aRideStartsAndEndsWithItsKindAndABucketOnly() {
        let app = app()
        app.startRide(nil)
        app.ride?.start()
        app.closeRide()
        #expect(sent("ride_started").map(\.properties) == [["kind": .string("indoor"), "planned": .bool(false)]])
        #expect(sent("ride_ended").map(\.properties)
            == [["kind": .string("indoor"), "saved": .bool(false), "duration_bucket": .string("<15m")]])
    }

    @Test func aRideNeverStartedIsNoRide() {
        let app = app()
        app.startRide(nil)
        app.closeRide()
        #expect(sent("ride_started").isEmpty && sent("ride_ended").isEmpty)
    }

    @Test func theSessionsFunctionsReportWhatTheyDid() async throws {
        let app = app()
        await app.rateActivity(id: try #require(app.training.activities.first?.id), rpe: 5)
        await app.completeOnboarding(app.training.profile)
        #expect(sent("activity_rated").count == 1)
        #expect(sent("onboarding_completed").map(\.properties) == [["from_sample": .bool(false)]])
    }

    @Test func storeErrorsArriveWithTheirTypeAndSource() throws {
        let app = app()
        app.reportError(URLError(.notConnectedToInternet), source: "sync")
        let error = try #require(sent("$exception").first)
        #expect(error.properties["source"] == .string("sync"))
        #expect(error.properties["$exception_type"] == .string("NSURLErrorDomain -1009"))
    }

    @Test func optingOutStopsEverythingButTheSwitchItself() async {
        let app = app()
        app.setSharesUsageData(false)
        #expect(!app.sharesUsageData)
        await app.handle(.replanTired)
        app.select(.progress)
        app.startRide(nil)
        app.ride?.start()
        app.closeRide()
        #expect(sink.events == ["telemetry_enabled", "telemetry_disabled"])
    }

    @Test func notSharingIsTheDefaultAndOnboardingAsksOnce() {
        let app = app(sharing: false)
        #expect(!app.sharesUsageData)
        #expect(app.asksUsageConsent)
        app.setSharesUsageData(false)
        #expect(!app.asksUsageConsent)
    }

    @Test func theMockAndTestsNeverSend() throws {
        #expect(!SharedDevice.mock().telemetry.isSending)
        #expect((AppSession.mock().telemetry as? TelemetryClient)?.isSending == false)
        let suite = "telemetry-app-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // The test host is sandboxed, so even a build with a key sends nothing.
        #expect(!AppTelemetry.live(defaults: defaults).isSending)
    }

    @Test func thePrivacyStepRenders() throws {
        let step = ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) { OnboardingPrivacyStep() }.padding(Theme.Spacing.xl)
        }
        try BatchSnapshots.render(step, name: "onboarding-privacy", size: CGSize(width: 560, height: 620))
        try BatchSnapshots.render(step, name: "onboarding-privacy-dark", size: CGSize(width: 560, height: 620), scheme: .dark)
    }
}
