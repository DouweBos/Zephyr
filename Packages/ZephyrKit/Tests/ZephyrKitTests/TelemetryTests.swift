import Foundation
import Testing
@testable import ZephyrKit

/// The consent gate: presence sends one heartbeat, full the catalog; no sink, the mock and Debug send nothing.
struct TelemetryTests {
  let sink = RecordingTelemetrySink()

  func client(_ defaults: UserDefaults? = nil) -> TelemetryClient {
    TelemetryClient(sink: sink, defaults: defaults, baseProperties: ["app_version": .string("0.9.0"), "client": .string("macos")])
  }

  @Test func presenceSendsOnlyTheLaunchHeartbeatWithTheVersion() {
    let telemetry = client()
    telemetry.start()
    telemetry.start()
    telemetry.capture(.rideStarted(kind: .route, planned: true))
    telemetry.screen("today")
    telemetry.captureError(type: "URLError", message: "offline", source: "sync")
    #expect(sink.events == ["$pageview"])
    #expect(sink.sent[0].properties["app_version"] == .string("0.9.0"))
    #expect(sink.sent[0].properties["product"] == .string("zephyr"))
    #expect(sink.sent[0].properties["client"] == nil)
  }

  @Test func fullSendsTheCatalogScreensAndErrorsWithBaseProperties() {
    let telemetry = client()
    telemetry.setMode(.full)
    telemetry.start()
    telemetry.capture(.actionPerformed(action: "syncNow"))
    telemetry.screen("plan")
    telemetry.captureError(type: "URLError", message: "no file at /Users/sam/Library", source: "sync")
    #expect(sink.events == ["telemetry_enabled", "$pageview", "app_launched", "action_performed", "$screen", "$exception"])
    #expect(sink.sent[3].properties["action"] == .string("syncNow"))
    #expect(sink.sent[3].properties["client"] == .string("macos"))
    #expect(sink.sent[4].properties["$screen_name"] == .string("plan"))
    #expect(sink.sent[5].properties["$exception_message"] == .string("no file at /Users/<user>/Library"))
  }

  @Test func optingOutRecordsItselfThenStopsEverything() {
    let telemetry = client()
    telemetry.setMode(.full)
    telemetry.setMode(.presence)
    telemetry.capture(.signedIn)
    telemetry.screen("today")
    telemetry.captureError(type: "E", message: "m", source: "s")
    #expect(sink.events == ["telemetry_enabled", "telemetry_disabled"])
    #expect(sink.flushes == 1)
  }

  @Test func theChoiceIsKeptAndAnsweredOnce() throws {
    let suite = "telemetry-tests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(!client(defaults).hasAnsweredConsent)
    client(defaults).setMode(.full)
    let reopened = client(defaults)
    #expect(reopened.mode == .full)
    #expect(reopened.hasAnsweredConsent)
  }

  @Test func noSinkSendsNothingInAnyMode() {
    let telemetry = TelemetryClient.off()
    telemetry.setMode(.full)
    telemetry.start()
    telemetry.capture(.launched)
    #expect(!telemetry.isSending)
    #expect(sink.sent.isEmpty)
  }

  @Test func onlyAReleaseBuildWithAKeySendsAndTheMockNever() {
    #expect(TelemetryClient.sends(key: "phc_x", isMock: false, isDebug: false, debugOptIn: false))
    #expect(!TelemetryClient.sends(key: "", isMock: false, isDebug: false, debugOptIn: false))
    #expect(!TelemetryClient.sends(key: nil, isMock: false, isDebug: false, debugOptIn: true))
    #expect(!TelemetryClient.sends(key: "phc_x", isMock: true, isDebug: false, debugOptIn: true))
    #expect(!TelemetryClient.sends(key: "phc_x", isMock: false, isDebug: true, debugOptIn: false))
    #expect(TelemetryClient.sends(key: "phc_x", isMock: false, isDebug: true, debugOptIn: true))
  }

  @Test func ridesLeaveWithBucketsNotNumbers() {
    let event = TelemetryEvent.rideEnded(kind: .freeRide, saved: true, minutes: 72)
    #expect(event.properties == ["kind": .string("free_ride"), "saved": .bool(true), "duration_bucket": .string("60-90m")])
    #expect(TelemetryEvent.durationBucket(5) == "<15m")
    #expect(TelemetryEvent.durationBucket(200) == "90m+")
  }

  @Test func scrubbingTakesOutPathsAndEmails() {
    #expect(TelemetryClient.scrub("sam@example.com failed in /private/var/folders/x") == "<email> failed in /private/var/<path>")
  }
}
