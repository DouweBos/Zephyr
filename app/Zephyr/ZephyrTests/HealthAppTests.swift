import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct HealthAppTests {
    @Test func optingInAsksForAccessAndALowHRVWeekLowersReadiness() async throws {
        let app = AppSession.mock()
        let plan = app.training.plan
        let source = MockHealthSource()
        let health = HealthStore(source: source, training: app.training, defaults: nil)
        let before = try #require(app.training.readiness)
        #expect(!health.isEnabled && app.training.todaysHealth.isEmpty)

        await health.setEnabled(true)
        #expect(source.accessRequests == 1)
        let hrv = try #require(health.readings[.hrv]?.marker)
        #expect(hrv.status == .low)
        let after = try #require(app.training.readiness)
        #expect(after.score == before.score - 8)
        #expect(after.factors.contains { $0.title == "HRV" && $0.points < 0 })
        #expect(after.source == "From your training load and Health")
        #expect(app.training.plan == plan)
    }

    @Test func turningHealthOffForgetsTheMarkers() async throws {
        let app = AppSession.mock()
        let before = try #require(app.training.readiness)
        await app.health.setEnabled(true)
        #expect(!app.training.todaysHealth.isEmpty)
        await app.health.setEnabled(false)
        #expect(app.training.profile.health == nil && app.health.readings.isEmpty)
        #expect(try #require(app.training.readiness) == before)
    }

    @Test func refusedAccessReadsAsNoDataAndReadinessIsTheCheckInAlone() async throws {
        let app = AppSession.mock()
        await app.checkIn(.tired)
        let before = try #require(app.training.readiness)
        let health = HealthStore(source: MockHealthSource(data: .empty), training: app.training, defaults: nil)
        await health.setEnabled(true)
        #expect(HealthMarker.Kind.allCases.allSatisfy { health.readings[$0] == .noData })
        #expect(app.training.todaysHealth.isEmpty)
        #expect(try #require(app.training.readiness) == before)
    }

    @Test func withoutHealthKitTheMacShowsWhatTheIPhoneSynced() async throws {
        let app = AppSession.mock()
        let health = HealthStore(source: nil, training: app.training, defaults: nil, enabled: true)
        #expect(!health.isAvailable)
        await health.refresh()
        #expect(health.readings.isEmpty && app.training.todaysHealth.isEmpty)
        // Days the iPhone sent count in the Mac's readiness, as the backend scores them against its baseline.
        await app.training.recordHealth(HealthDay.days(from: Fixtures.healthReadings()))
        let scored = try #require(app.training.readiness).health
        let answered = HealthMarker.Kind.allCases.compactMap { app.training.todayAnswer?.healthReadings[$0]?.marker }
        #expect(!scored.isEmpty && scored == answered)
        #expect(scored.contains { $0.kind == .hrv && $0.status == .low })
    }

    @Test func theMacShowsEachSyncedMarkersWeekAndWhenItCame() throws {
        let today = Date.now
        var profile = AthleteProfile()
        profile.health = HealthSyncedPreview.week(today: today)
        let current = SyncedHealth(profile: profile, today: today)
        #expect(SyncedHealthRows.line(current, today: today).hasPrefix("From Zephyr on your iPhone, today"))
        #expect(current.weeks.first { $0.kind == .hrv }?.strainDays == 4)
        let hrv = try #require(current.weeks.first { $0.kind == .hrv })
        #expect(SyncedMarkerWeek.weekLabel(hrv) == "Last 7 days: 7 synced, 4 on the strained side of normal")
        profile.health = HealthSyncedPreview.week(today: today, skipToday: true)
        let behind = SyncedHealth(profile: profile, today: today)
        #expect(SyncedHealthRows.line(behind, today: today).contains("Open Zephyr on your iPhone"))
        try render(Form {
            Section("Health") { SyncedHealthRows(synced: current, today: today) }
            Section("Not synced today") { SyncedHealthRows(synced: behind, today: today) }
            Section("Nothing synced") { SyncedHealthRows(synced: SyncedHealth(profile: AthleteProfile(), today: today), today: today) }
        }.formStyle(.grouped), "health-settings-mac-synced", width: 560, height: 620)
    }

    @Test func theOptInAndTheReadinessExplanationRender() async throws {
        let app = AppSession.mock()
        try render(Form { HealthSettingsSection() }.formStyle(.grouped).environment(app), "health-settings-off", height: 260)
        await app.health.setEnabled(true)
        try render(Form { HealthSettingsSection() }.formStyle(.grouped).environment(app), "health-settings-on", height: 480)
        await app.checkIn(.good)
        try render(ReadinessCard(readiness: app.training.readiness, feeling: .good).padding(), "readiness-with-health", height: 420)
    }

    @Test func sorenessAnswersBesideTheCheckInAndCounts() async throws {
        let app = AppSession.mock()
        await app.checkIn(.okay)
        let before = try #require(app.training.readiness)
        await app.recordSoreness(.verySore)
        let after = try #require(app.training.readiness)
        #expect(app.training.todaysSoreness == .verySore)
        #expect(after.score == before.score + Soreness.verySore.points)
        try render(ReadinessCard(readiness: after, feeling: .okay, soreness: .verySore).padding(), "readiness-soreness",
                   height: 420)
    }

    @Test func theRiderPicksWhichSourceHRVComesFrom() async throws {
        let app = AppSession.mock()
        var data = Fixtures.healthReadings()
        let today = Calendar.training.startOfDay(for: .now)
        for back in 0..<3 {
            let day = try #require(Calendar.training.date(byAdding: .day, value: -back, to: today))
            data.hrv.append(HealthSample(date: day.addingTimeInterval(23 * 3600), value: 70, source: "Ring"))
        }
        let health = HealthStore(source: MockHealthSource(data: data), training: app.training, defaults: nil)
        await health.setEnabled(true)
        #expect(health.hrvSources == ["Ring", "Apple Watch"])
        // The ring is newest but has no baseline yet, so HRV waits rather than mixing devices.
        #expect(health.readings[.hrv] == .learning(days: 3))
        health.pickHRVSource("Apple Watch")
        await health.upload?.value
        let hrv = try #require(health.readings[.hrv]?.marker)
        #expect(hrv.status == .low)
        // The backend scores the watch's days alone too.
        #expect(app.training.todaysHealth.contains { $0.kind == .hrv && $0.status == .low })
    }

    @Test func theCardLinksToSettingsHealthSection() async throws {
        let app = AppSession.mock()
        app.showHealthSettings()
        #expect(app.settingsFocus == .health)
        app.settingsFocusShown()
        #expect(app.settingsFocus == nil)
        await app.health.setEnabled(true)
        try render(ReadinessCard(readiness: app.training.readiness, onHealth: {}).padding(), "readiness-health-chips",
                   height: 420)
    }

    private func render(_ view: some View, _ name: String, width: CGFloat = 393, height: CGFloat) throws {
        let host = NSHostingView(rootView: view.background(Theme.background).environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "health")
    }
}
