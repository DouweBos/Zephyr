import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Segments in Zephyr Ride (spec/composites/zephyr-ride.md): timed live, shown at the finish, saved on
/// the activity and read back as records on the next ride.
@MainActor
struct ZephyrRideSegmentTests {
    private func rideTheSprint(_ app: AppSession, power: Double) throws -> ZephyrRideSession {
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "harbour-crit")))
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: power)
        ride.start()
        var sawLive = false
        for _ in 1...1200 {
            ride.tick(dt: 0.1)
            if ride.liveSegment?.segment.id == "havenmouth-sprint" { sawLive = true }
        }
        #expect(sawLive, "the live card shows inside the sprint")
        return ride
    }

    @Test func theSprintIsTimedShownAndSaved() throws {
        let app = AppSession.mock()
        let ride = try rideTheSprint(app, power: 260)
        let result = try #require(ride.efforts.first { $0.segmentID == "havenmouth-sprint" })
        #expect(result.seconds > 20 && result.seconds < 120)
        #expect(!result.erg, "a free ride rides the road")
        // Nobody rides round you on the crit, so the field is only who happened by; the engine's segment_rules.rs ranks it.
        #expect(ride.previousBest(on: "havenmouth-sprint", before: result) == nil, "first time timed")
        ride.finish()
        app.saveRide()
        let saved = try #require(ride.savedActivity?.segmentEfforts)
        #expect(saved.contains { $0.segmentID == "havenmouth-sprint" })
        app.closeZephyrRide()

        // The next ride knows your record and races its ghost, hard enough to beat the first ride.
        let again = try rideTheSprint(app, power: 480)
        #expect(again.history.personalRecord(on: "havenmouth-sprint")?.effort.seconds == result.seconds)
        let second = try #require(again.efforts.first { $0.segmentID == "havenmouth-sprint" })
        #expect(second.seconds < result.seconds)
        #expect(again.previousBest(on: "havenmouth-sprint", before: second) == result.seconds)
        let live = SegmentTimer.Live(segment: try #require(WorldMap.aeolia.segments.first { $0.id == "havenmouth-sprint" }),
                                                  elapsed: second.splits[6], metresToGo: 208, fraction: 0.6, field: second.field)
        let banner = SegmentResultBanner(effort: second, previousBest: result.seconds)
        again.finish()
        let history = SegmentHistory(activities: app.training.activities)
        let crit = try #require(EngineRoutes.route(id: "three-walls"))
        try render("ride-segment-live", SegmentLiveCard(live: live, ghost: again.ghostDelta(live) ?? -2.4), CGSize(width: 300, height: 150))
        try render("ride-segment-result", banner, CGSize(width: 340, height: 230))
        try render("ride-summary-segments", RideSummaryCard(ride: again) {}.environment(app), CGSize(width: 960, height: 1_000))
        try render("route-segments", RouteSegmentsCard(segments: crit.segments, history: history), CGSize(width: 760, height: 360))
    }

    @Test func theGhostGapComesFromTheEngine() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "harbour-crit")))
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        // A best no ride could match, so it stays the ghost whatever else the server answers.
        let best = SegmentsAnswer.Best(seconds: 10, riddenAt: "2027-01-01T08:00:00Z", erg: false, trace: (0...100).map { Double($0) / 10 })
        ride.serveSegmentResults(SegmentsAnswer(segments: [.init(segmentID: "havenmouth-sprint", best: best)]))
        trainer.simulate(power: 300)
        ride.start()
        var gaps: [Double] = []
        for _ in 1...1200 {
            ride.tick(dt: 0.1)
            if let live = ride.liveSegment, live.segment.id == "havenmouth-sprint", let gap = ride.ghostDelta(live) { gaps.append(gap) }
        }
        #expect(!gaps.isEmpty, "the live card has a gap to the ghost")
        #expect(gaps.allSatisfy { $0 >= 0 } && (gaps.last ?? 0) > 5, "behind a ghost that rode it in 10 s")
        #expect(ride.liveSegment == nil || ride.ghostGap == nil || ride.liveSegment?.segment.id != "havenmouth-sprint")
    }

    @Test func theResultShowsYourPlaceOnTheBoard() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "harbour-crit")))
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        // Two riders no one could catch, two no one could miss: any honest sprint is third of five.
        let board: [SegmentsAnswer.BoardEntry] = [.init(name: "Ana", seconds: 5), .init(name: "Ben", seconds: 6),
                                                  .init(name: "Cas", seconds: 500), .init(name: "Dirk", seconds: 600)]
        ride.serveSegmentResults(SegmentsAnswer(segments: [.init(segmentID: "havenmouth-sprint", best: nil, board: board)]))
        trainer.simulate(power: 300)
        ride.start()
        var rivals: Set<String> = []
        var place: SegmentPlace?
        var result: SegmentEffort?
        for _ in 1...1200 {
            ride.tick(dt: 0.1)
            if ride.liveSegment?.segment.id == "havenmouth-sprint", let race = ride.headToHead { rivals.insert(race.name) }
            if let shown = ride.segmentResult, shown.segmentID == "havenmouth-sprint", place == nil {
                place = ride.segmentPlace
                result = shown
            }
        }
        #expect(rivals == ["Ben"], "the head-to-head is the next rider ahead")
        let shown = try #require(place)
        #expect(shown.place == 3 && shown.size == 5)
        #expect(SegmentFormat.boardPlace(shown) == "3/5")
        // The mock's server seeds a best on every segment; the PR is judged against it.
        let effort = try #require(result)
        #expect(shown.pr == (shown.previousBest.map { effort.seconds < $0 } ?? true))
        let banner = SegmentResultBanner(effort: effort, previousBest: nil, place: shown)
        #expect(banner.verdict.hasPrefix(shown.previousBest == nil ? "First time timed" : shown.pr ? "New PR" : "+"))
        try render("ride-segment-board", VStack { SegmentHeadToHeadCard(race: .preview); banner }, CGSize(width: 420, height: 360))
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
        let route = try #require(EngineRoutes.route(id: "harbour-crit"))
        app.openZephyrRide(template: template)
        app.startZephyrRide(route: route, workout: RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp,
                                                                physics: app.ridePhysics, route: route, startM: 0))
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: 200)
        ride.start()
        for _ in 1...1200 { ride.tick(dt: 0.1) }
        #expect(ride.isInWorkout, "the HUD keeps segments to one line")
        let effort = try #require(ride.efforts.first)
        #expect(effort.erg)
    }
}
