import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Segments in Zephyr Ride (spec/composites/zephyr-ride.md): timed live with the group, shown at the finish, saved on
/// the activity and read back as records on the next ride.
@MainActor
struct ZephyrRideSegmentTests {
    private func rideTheSprint(_ app: AppSession, power: Double) throws -> ZephyrRideSession {
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "harbour-crit")))
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: power)
        ride.start()
        let start = Date.now
        var sawLive = false
        for k in 1...1200 {
            ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1))
            if ride.liveSegment?.segment.id == "havenmouth-sprint" { sawLive = true }
        }
        #expect(sawLive, "the live card shows inside the sprint")
        return ride
    }

    @Test func theSprintIsTimedShownAndSaved() throws {
        let app = AppSession.mock()
        let ride = try rideTheSprint(app, power: 260)
        let result = try #require(ride.segments.efforts.first { $0.segmentID == "havenmouth-sprint" })
        #expect(result.seconds > 20 && result.seconds < 120)
        #expect(!result.erg, "a free ride rides the road")
        #expect(!result.field.isEmpty, "the group rode it too")
        #expect(ride.previousBest(on: "havenmouth-sprint", before: result) == nil, "first time timed")
        ride.finish()
        let saved = try #require(ride.savedActivity?.segmentEfforts)
        #expect(saved.contains { $0.segmentID == "havenmouth-sprint" })
        app.closeZephyrRide()

        // The next ride knows your record and races its ghost. Hard enough to beat the first ride even off the front, without its draft.
        let again = try rideTheSprint(app, power: 480)
        #expect(again.history.personalRecord(on: "havenmouth-sprint")?.effort.seconds == result.seconds)
        let second = try #require(again.segments.efforts.first { $0.segmentID == "havenmouth-sprint" })
        #expect(second.seconds < result.seconds)
        #expect(again.previousBest(on: "havenmouth-sprint", before: second) == result.seconds)
        let live = SegmentTimer.Live(segment: try #require(WorldMap.aeolia.segments.first { $0.id == "havenmouth-sprint" }),
                                                  elapsed: second.splits[6], metresToGo: 208, fraction: 0.6, field: second.field)
        let banner = SegmentResultBanner(effort: second, previousBest: result.seconds)
        again.finish()
        let history = SegmentHistory(activities: app.training.activities)
        let crit = try #require(RouteLibrary.route(id: "three-walls"))
        try render("ride-segment-live", SegmentLiveCard(live: live, ghost: again.ghostDelta(live) ?? -2.4), CGSize(width: 300, height: 150))
        try render("ride-segment-result", banner, CGSize(width: 340, height: 230))
        try render("ride-summary-segments", RideSummaryCard(ride: again) {}.environment(app), CGSize(width: 760, height: 420))
        try render("route-segments", RouteSegmentsCard(segments: crit.segments, history: history), CGSize(width: 760, height: 360))
    }

    /// Into build/snapshots/world/ for a look, dark as the ride is.
    private func render(_ name: String, _ view: some View, _ size: CGSize) throws {
        let host = NSHostingView(rootView: view.padding().background(Theme.World.sky).environment(\.colorScheme, .dark))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name)
    }

    @Test func aWorkoutInErgStillTimesSegmentsAndMarksThem() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let template = try #require(WorkoutLibrary.template(id: "tempo-sprint-6x3"))
        let route = try #require(RouteLibrary.route(id: "harbour-crit"))
        app.openZephyrRide(template: template)
        app.startZephyrRide(route: route, workout: RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp,
                                                                physics: app.ridePhysics, route: route, startM: 0))
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: 200)
        ride.start()
        let start = Date.now
        for k in 1...1200 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        #expect(ride.isInWorkout, "the HUD keeps segments to one line")
        let effort = try #require(ride.segments.efforts.first)
        #expect(effort.erg)
    }
}
