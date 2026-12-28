import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Renders the ride's newer cards to `build/snapshots/world/` for a look: the workout picker, and more as they come.
@MainActor
struct RideFeatureSnapshotTests {
    static func render(_ view: some View, name: String, size: CGSize, scheme: ColorScheme = .dark, settle: Double = 0.3) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(settle))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name)
    }

    @Test func theWorkoutPickerRenders() throws {
        let app = AppSession.mock()
        let session = try #require(app.plannedRideThisWeek)
        let today = (template: try #require(session.rideTemplate), session: session)
        try Self.render(RideWorkoutPicker(today: today, isRidingWorkout: false, start: { _, _ in }, dropToFreeRide: {}, close: {})
            .padding().background(Theme.World.sky), name: "ride-workout-picker", size: CGSize(width: 480, height: 620))
        try Self.render(RideWorkoutPicker(today: nil, isRidingWorkout: true, start: { _, _ in }, dropToFreeRide: {}, close: {})
            .padding().background(Theme.World.sky), name: "ride-workout-picker-riding", size: CGSize(width: 480, height: 220))
    }

    @Test func theAnnouncementsRender() throws {
        let lines: [RideAnnouncement] = [
            .init(kind: .attack, message: "Mara Kessel attacks"),
            .init(kind: .breakaway, message: "Joost Verhagen and Ines Duarte go up the road"),
            .init(kind: .caught, message: "The break is caught"),
            .init(kind: .sprint, message: "Sprint on: Havenmouth Sprint"),
            .init(kind: .kom, message: "KOM line in 450 m: Beacon Hill")
        ]
        let view = VStack(spacing: Theme.Spacing.md) { ForEach(lines, id: \.self) { RideAnnouncementToast(announcement: $0) } }
            .padding().background(Theme.World.sky)
        try Self.render(view, name: "ride-announcements", size: CGSize(width: 480, height: 360))
    }

    @Test func theLevelUpMomentRenders() throws {
        let view = LevelUpMoment(level: 18, unlock: "Violet mirror lenses", settled: true).padding(40).background(Theme.World.sky)
        try Self.render(view, name: "ride-level-up", size: CGSize(width: 520, height: 360), settle: 2)
    }

    @Test func theSummaryShowsTheRouteAndTheTrace() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 210)
        ride.start()
        let start = Date.now
        for k in 1...12_000 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        ride.finish()
        #expect(ride.savedActivity?.streams != nil)
        MinimapBackdrop.prepare()
        let view = RideSummaryCard(ride: ride) {}.environment(app).padding().background(Theme.World.sky)
        try Self.render(view, name: "ride-summary-map-trace", size: CGSize(width: 780, height: 620), settle: 1)
    }
}
