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
        let route = try #require(EngineRoutes.route(id: "harbour-loop"))
        let before = app.training.progression
        #expect(before.badge(for: route.id)?.isEarned == false)
        // A week before the plan began, so no planned session claims it: ridden today it may complete today's session
        // and earn the on-plan bonus too, depending on the weekday.
        let planStart = try #require(app.training.plan.weeks.map(\.start).min())
        var ride = Activity(id: "zephyr-new", source: .zephyr, name: route.name, sport: .virtualRide,
                            startDate: planStart.addingTimeInterval(-7 * 86_400 + 10 * 3600), durationSec: 3000,
                            distanceM: route.lengthM + 10, tss: 45)
        ride.routeID = route.id
        ride.routeStartM = 0
        // The backend keeps the route only when the ride's heights over its distance follow it, as the engine records them.
        let metres = (0..<3000).map { Double($0) * (route.lengthM + 10) / 2999 }
        ride.streams = ActivityStreams(time: Array(0..<3000), distance: metres, altitude: metres.map { route.elevation(at: $0) })
        app.finishRide(ride, fit: nil)
        await app.rideUpload?.value
        let moment = try #require(app.lastRideProgress)
        #expect(moment.xp == 500)
        #expect(moment.bonus == .none)
        #expect(moment.routeBadges.map(\.title) == [route.name])
        #expect(app.training.progression.xp == before.xp + 500)
    }

    @Test func theFinishedRidesProgressGoesToThePhone() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        trainer.connect(MockTrainer.kickr)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 200)
        ride.start()
        for _ in 1...750 { ride.tick(dt: 0.1) }
        ride.finish()
        app.saveRide()
        // The ride's XP comes back with the backend's answer.
        await app.rideUpload?.value
        guard case .status(let status) = app.rideRemoteMessage else { Issue.record("no status"); return }
        #expect(status.phase == .finished)
        #expect(status.progress == app.lastRideProgress)
        #expect((status.progress?.xp ?? 0) > 0)
    }

    @Test func levelsLockGarageChoicesUntilTheyreReached() throws {
        let app = AppSession.mock()
        let garage = app.training.progression.garage
        #expect(app.training.isUnlocked(.paint(.white)))
        // The server's answer says what's locked; the app only reads it.
        let lock = try #require(garage.locked.first)
        #expect(garage.next?.level == lock.level)
        #expect(garage.unlocked + garage.locked.count == garage.total)
        let item = try #require(Self.items.first { $0.key == lock.key })
        #expect(!app.training.isUnlocked(item))
        #expect(app.training.progression.ride.levels.first?.number == app.training.progression.level.number + 1)
    }

    private static let items: [GarageItem] = RiderLook.Paint.allCases.map(GarageItem.paint)
        + RiderLook.KitDesign.allCases.map(GarageItem.design) + RiderLook.Sponsor.allCases.map(GarageItem.sponsor)
        + RiderLook.Lens.allCases.map(GarageItem.lens) + RiderLook.Rims.allCases.map(GarageItem.rims) + [.tanWalls]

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
        let app = AppSession.mock()
        try render(GarageOptions(look: .standard, progression: app.training.progression) { _ in }, "garage-options-locked", width: 380,
                   height: 1600)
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
