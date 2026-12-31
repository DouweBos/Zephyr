import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// A session ridden in Zephyr shows on its detail how it followed the plan: per interval, compliance, load and zones.
@MainActor
struct SessionComplianceTests {
    @Test func aWorkoutRiddenInsideAFreeRideLeavesItsComplianceOnTheSession() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 150)
        ride.start()
        var clock = Date.now
        func pedal(seconds: Int) {
            for _ in 0..<(seconds * 10) {
                clock = clock.addingTimeInterval(0.1)
                ride.tick(dt: 0.1)
            }
        }
        pedal(seconds: 60)
        let session = try #require(app.plannedRideThisWeek)
        app.startWorkoutInRide(try #require(session.rideTemplate), session: session)
        let workoutSeconds = 1200
        for _ in 0..<workoutSeconds {
            trainer.simulate(power: ride.player?.askedWatts ?? 150)
            pedal(seconds: 1)
        }
        ride.finish()
        app.saveRide()
        await app.rideUpload?.value

        let done = try #require(app.training.session(id: session.id))
        let activity = try #require(app.training.activity(id: done.activityID))
        let compliance = try #require(activity.compliance)
        #expect(compliance.plannedTSS == session.plannedTSS)
        #expect(compliance.actualTSS == activity.sessionTSS)
        // Zones cover the workout's part only, not the free riding before it.
        let zoned = compliance.timeInZone.values.reduce(0, +)
        #expect(abs(zoned - workoutSeconds) <= 2)
        if !compliance.intervals.isEmpty { #expect((compliance.score ?? 0) > 0.9) }
        #expect(SessionReview.verdict(activity, for: done) != .overdone)

        let back = try JSONDecoder().decode(Activity.self, from: try JSONEncoder().encode(activity))
        #expect(back.compliance == compliance)
    }

    @Test func theComplianceCardRenders() throws {
        let view = VStack(spacing: Theme.Spacing.lg) {
            SessionComplianceCard(compliance: .preview, verdict: .asPlanned)
            TimeInZonesCard(seconds: WorkoutCompliance.preview.timeInZone, period: "This workout")
        }
        .padding().frame(width: 560, height: 720, alignment: .top).background(Theme.background)
        try RideFeatureSnapshotTests.render(view, name: "session-compliance", size: CGSize(width: 560, height: 720))
    }
}
