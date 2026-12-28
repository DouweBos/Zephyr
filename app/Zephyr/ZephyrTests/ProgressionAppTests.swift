import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// XP, levels and badges in the app: derived from the store after every change, locking Garage choices, and rendering
/// to `build/snapshots/progression/`.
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
}
