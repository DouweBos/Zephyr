import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// XP, levels and badges in the app: derived from the store after every change, shown after a ride and on the phone,
/// locking Garage choices, and rendering to `build/snapshots/progression/`.
@MainActor
@Suite(.serialized)
struct ProgressionAppTests {
    @Test func theMockHasALevelAPlanPastAndRouteBadges() {
        let app = AppSession.mock()
        let progression = app.training.progression
        #expect(progression.level.number > 1)
        #expect(progression.earnedBadges > 0)
        #expect(app.training.plan.weeks.contains { $0.start < Calendar.training.startOfWeek(for: .now) })
    }

    @Test func aSavedRideComesBackWithItsXPAndBadge() async throws {
        let app = AppSession.mock()
        let route = try #require(RouteLibrary.route(id: "harbour-loop"))
        let before = app.training.progression
        #expect(before.badge(for: route.id)?.isEarned == false)
        // A week before the plan began, so no planned session claims it: ridden today it may complete today's session
        // and earn the on-plan bonus too, depending on the weekday.
        let planStart = try #require(app.training.plan.weeks.map(\.start).min())
        var ride = Activity(id: "zephyr-new", source: .zephyr, name: route.name, sport: .virtualRide,
                            startDate: planStart.addingTimeInterval(-7 * 86_400 + 10 * 3600), durationSec: 3000,
                            distanceM: route.lengthM + 10, tss: 45)
        ride.routeID = route.id
        app.finishRide(ride)
        await app.rideUpload?.value
        let moment = try #require(app.lastRideProgress)
        #expect(moment.xp == 500)
        #expect(moment.bonus == .none)
        #expect(moment.routeBadges.map(\.title) == [route.name])
        #expect(app.training.progression.xp == before.xp + 500)
    }

    @Test func theFinishedRidesProgressGoesToThePhone() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        trainer.connect(MockTrainer.kickr)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 200)
        ride.start()
        let start = Date.now
        for k in 1...750 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        ride.finish()
        guard case .status(let status) = app.rideRemoteMessage else { Issue.record("no status"); return }
        #expect(status.phase == .finished)
        #expect(status.progress == app.lastRideProgress)
        #expect((status.progress?.xp ?? 0) > 0)
    }

    @Test func aLevelUpIsSaidDuringAWorkoutAsARideToast() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let session = try #require(app.plannedRideThisWeek)
        await app.rideWorkoutNow(template: try #require(session.rideTemplate), session: session)
        let ride = try #require(app.zephyrRide)
        let history = Activity(id: "h", source: .zephyr, name: "Ride", sport: .virtualRide, startDate: .now.addingTimeInterval(-86_400 * 3),
                               durationSec: 99 * 60, tss: 60)
        let almost = Progression.compute(activities: [history], plan: TrainingPlan(anchor: .now, weeks: []), now: .now,
                                         world: ProgressionWorld(routes: [], climbs: [], segmentIDs: []))
        ride.progressWatch = RideProgressWatch(progression: almost, minutesToday: 0, routeID: nil)
        ride.worldLoading(.ready)
        trainer.simulate(power: 200)
        ride.start()
        let start = Date.now
        var said: [RideAnnouncement] = []
        for k in 1...700 {
            ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1))
            if let line = ride.announcement, said.last != line { said.append(line) }
        }
        #expect(ride.isInWorkout)
        #expect(said.contains { $0.kind == .levelUp && $0.message.hasPrefix("Level 2") && $0.level == 2 })
    }

    @Test func levelsLockGarageChoicesUntilTheyreReached() {
        let app = AppSession.mock()
        let level = app.training.progression.level.number
        #expect(app.training.isUnlocked(.paint(.white)))
        if let next = GarageUnlocks.next(after: level) { #expect(!app.training.isUnlocked(next.item)) }
    }

    // MARK: - Snapshots

    private func render(_ view: some View, _ name: String, width: CGFloat, height: CGFloat) throws {
        let host = NSHostingView(rootView: view.background(Theme.background).environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "progression")
    }

    @Test func theAchievementsPageRenders() throws {
        let app = AppSession.mock()
        let page = NavigationStack { AchievementsView() }.environment(app)
        try render(page, "achievements-mac", width: 860, height: 2000)
        try render(page, "achievements-iphone", width: 390, height: 2600)
        try render(LevelCard(progression: app.training.progression, opensAchievements: true).padding().environment(app),
                   "level-card-iphone", width: 390, height: 220)
    }

    @Test func theGarageUnlocksRender() throws {
        try render(GarageOptions(look: .standard, level: 4) { _ in }, "garage-options-level-4", width: 380, height: 1600)
    }

    @Test func theRideMomentRendersOnTheSummaryAndThePhone() throws {
        let moment = VStack { ProgressMomentView(moment: .preview) }
            .padding(Theme.Spacing.xl)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
            .padding()
        try render(moment, "ride-summary-moment", width: 560, height: 300)
        let toasts = VStack(spacing: Theme.Spacing.md) {
            RideAnnouncementToast(announcement: .init(kind: .levelUp, message: "Level 11: Gold mirror lenses unlocked"))
            RideAnnouncementToast(announcement: .init(kind: .badge, message: "Route badge: Polder Ring"))
        }
        .padding()
        try render(toasts, "ride-progress-toasts", width: 480, height: 160)
        var status = RideRemoteStatus(title: "Polder Ring", phase: .finished, speed: 0, distance: 24_300, elapsedSec: 2_700)
        status.progress = .preview
        try render(RideRemoteView(status: status, send: { _ in }, close: {}), "remote-level-up-iphone", width: 390, height: 844)
    }
}
