import Foundation
import AppKit
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct RideRemoteHostTests {
    @Test func thePhoneSeesTheRideAndDrivesIt() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        app.openZephyrRide(template: template)
        let route = try #require(EngineRoutes.route(id: "polder-loop"))
        let matched = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics,
                                   route: route, startM: 0)
        app.startZephyrRide(route: route, workout: matched)
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        #expect(ride.remoteStatus.phase == .ready)

        trainer.simulate(power: 250)
        ride.perform(.start)
        ride.second()
        let riding = ride.remoteStatus
        #expect(riding.phase == .riding)
        #expect(riding.title == template.name)
        #expect(riding.power == 250)
        #expect(riding.interval?.targetWatts == ride.player?.targetWatts)
        #expect(riding.junction == nil)
        #expect(riding.interval?.zone != nil)
        #expect(riding.interval?.averagePercent != nil)
        #expect(riding.interval?.note == nil)
        ride.perform(.toggleErg)
        #expect(ride.remoteStatus.interval?.note == "Riding the road")
        #expect(ride.remoteStatus.interval?.targetWatts == ride.player?.targetWatts)
        ride.perform(.toggleErg)

        let target = ride.player?.targetWatts ?? 0
        ride.perform(.harder)
        #expect((ride.player?.targetWatts ?? 0) > target)
        ride.perform(.togglePause)
        #expect(ride.remoteStatus.phase == .paused)
        ride.perform(.togglePause)
        ride.perform(.finish)
        #expect(ride.remoteStatus.phase == .finished)
    }

    @Test func thePhoneShiftsAndSetsTheDifficultyOnlyOnTheRoad() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.setFeel(TrainerFeel(virtualShifting: true), keep: false)
        ride.worldLoading(.ready)
        trainer.simulate(power: 200)
        ride.perform(.start)
        ride.second()
        #expect(ride.remoteStatus.gear == VirtualGears.neutral && ride.remoteStatus.trainerDifficulty == 50)
        ride.perform(.shift(up: true))
        ride.perform(.shift(up: true))
        #expect(ride.remoteStatus.gear == VirtualGears.neutral + 2)
        ride.onFeelChange = { _ in }
        ride.perform(.trainerDifficulty(75))
        #expect(ride.feel.difficulty == 0.75 && ride.remoteStatus.trainerDifficulty == 75)
        // In ERG the phone sees no gear, and a shift from it does nothing.
        app.startWorkoutInRide(try #require(WorkoutLibrary.template(id: "vo2-5x4")))
        for _ in 0...TrainerHandover.longestSeconds { ride.second() }
        #expect(ride.isErg && ride.remoteStatus.gear == nil)
        ride.perform(.shift(up: true))
        #expect(ride.gear == VirtualGears.neutral + 2)
    }

    @Test func turnsFromThePhoneSteerAFreeRide() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        ride.perform(.turn(.left))
        let junction = try #require(ride.remoteStatus.junction)
        #expect(junction.turn == .left)
        #expect(junction.name == "Hawthorn Green")
    }

    @Test func thePhoneSeesSegmentsAndLapsAndSwitchesWorkouts() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let route = try #require(EngineRoutes.route(id: "coast-road") ?? EngineRoutes.aeolia.first { !$0.segments.isEmpty })
        app.startZephyrRide(route: route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 260)
        ride.start()
        let first = try #require(route.segments.first)
        guard case .status(let before) = app.rideRemoteMessage else { Issue.record("no status"); return }
        #expect(before.nextSegment?.name == first.segment.name)
        #expect(before.laps == 1 && before.inWorkout == false)
        // Through the first segment: the live pass shows, then its result.
        var clock = Date.now, sawLive = false
        while ride.distance < first.endM + 5 {
            clock = clock.addingTimeInterval(0.1)
            ride.tick(dt: 0.1)
            if ride.remoteStatus.segment?.name == first.segment.name { sawLive = true }
        }
        ride.second()
        #expect(sawLive)
        #expect(ride.remoteStatus.segmentResult?.name == first.segment.name)
        #expect(ride.remoteStatus.segmentResult?.previousBest == nil || ride.remoteStatus.segmentResult?.isRecord != nil)

        app.performRideRemote(.lap)
        #expect(ride.remoteStatus.laps == 2)
        // Today's ride from the phone, held a minute longer, then back to free riding.
        if let today = app.todaysRideToStart {
            guard case .status(let free) = app.rideRemoteMessage else { Issue.record("no status"); return }
            #expect(free.todaysWorkout == today.template.name)
            app.performRideRemote(.startTodaysWorkout)
            #expect(ride.plannedSession?.id == today.session.id)
        } else {
            ride.startWorkout(try #require(WorkoutLibrary.templates(in: .sweetSpot).first))
        }
        #expect(ride.remoteStatus.inWorkout == true)
        let left = ride.player?.timeLeftInInterval ?? 0
        app.performRideRemote(.extendInterval)
        #expect(ride.player?.timeLeftInInterval == left + WorkoutPlayer.extendSeconds)
        app.performRideRemote(.freeRide)
        #expect(ride.remoteStatus.inWorkout == false && ride.player == nil)
    }

    @Test func theMacSaysIdleWithoutARide() throws {
        let app = AppSession.mock()
        #expect(app.rideRemoteMessage == .idle)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        app.zephyrRide?.worldLoading(.ready)
        guard case .status(let status) = app.rideRemoteMessage else { Issue.record("no status"); return }
        #expect(status.title == "Polder Loop")
    }
}

@MainActor
struct RideRemoteSnapshotTests {
    @Test func theClassicClimbCardsRender() throws {
        // The engine's seeded list is the server's, in Summit Isle's gates' order.
        #expect(EngineRoutes.climbs().map(\.routeID) == ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"])
        let alpe = try #require(EngineRoutes.route(id: "alpe-dhuez")), ventoux = try #require(EngineRoutes.route(id: "ventoux-bedoin"))
        let views: [String: AnyView] = [
            "classic-climb-card": AnyView(ClassicClimbCard(route: alpe, climb: try #require(EngineRoutes.climbs().first { $0.routeID == alpe.id }))),
            "classic-climb-detail": AnyView(ClassicClimbDetailCard(route: ventoux, island: try #require(ClimbRoutes.island(for: ventoux))))
        ]
        for (name, view) in views {
            let size = name == "classic-climb-card" ? CGSize(width: 380, height: 200) : CGSize(width: 760, height: 640)
            let host = NSHostingView(rootView: view.padding().background(Theme.background).environment(\.colorScheme, .light))
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now.addingTimeInterval(0.3))
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try SnapshotWriter.save(try #require(bitmap.cgImage), name: name)
        }
    }

    @Test func aFinishedWorkoutSummaryRenders() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let session = try #require(app.plannedRideThisWeek)
        await app.rideWorkoutNow(template: try #require(session.rideTemplate), session: session)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: 230)
        ride.start()
        // On target through the workout, fading on the last intervals; a few skips to keep it short.
        for k in 1...30_000 {
            if k % 10 == 0, let player = ride.player {
                let fade = (player.currentIndex ?? 0) >= player.intervals.count - 4 ? 0.85 : 1.01
                trainer.simulate(power: (player.askedWatts ?? 150) * fade)
            }
            if k % 3000 == 0 { ride.skipInterval() }
            ride.tick(dt: 0.1)
        }
        let card = RideWorkoutCard(player: try #require(ride.player), steps: try #require(ride.template).steps(for: .indoor),
                                   ftp: ride.ftp, intervalAverage: 231)
        ride.finish()
        let summary = RideSummaryCard(ride: ride, planChanges: app.lastRideChanges) {}
        let views: [String: AnyView] = [
            "ride-workout-card": AnyView(card.padding().background(Theme.World.sky)),
            "ride-summary-workout": AnyView(summary.environment(app).padding().background(Theme.World.sky))
        ]
        for (name, view) in views {
            let size = name == "ride-workout-card" ? CGSize(width: 820, height: 200) : CGSize(width: 960, height: 1_100)
            let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now.addingTimeInterval(0.3))
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try SnapshotWriter.save(try #require(bitmap.cgImage), name: name)
        }
    }

    @Test func theRemoteRenders() throws {
        let views: [(String, AnyView)] = [
            ("remote-riding", AnyView(RideRemoteView(status: .preview, send: { _ in }, close: {}))),
            ("remote-ready", AnyView(RideRemoteView(status: RideRemoteStatus(title: "Polder Loop", phase: .ready), send: { _ in }, close: {}))),
            ("remote-banner", AnyView(RideRemoteBanner(status: .preview, open: {}).padding().background(Theme.background))),
            ("remote-pacer", AnyView(RideRemoteView(status: .pacerPreview, send: { _ in }, close: {}))),
            ("remote-segment", AnyView(RideRemoteView(status: .segmentPreview, send: { _ in }, close: {}))),
            ("ride-rider-list", AnyView(RiderListCard(standings: GroupStanding.preview, draft: 0.34).padding().background(Theme.World.sky)))
        ]
        for (name, view) in views {
            // A hosting view, not ImageRenderer: that leaves navigation stacks and scroll views blank.
            let host = NSHostingView(rootView: view.environment(\.colorScheme, .light).environment(\.glassAsMaterial, true))
            let height: CGFloat = switch name {
            case "remote-banner": 120
            case "ride-rider-list": 300
            default: 1100
            }
            host.frame = CGRect(x: 0, y: 0, width: name == "ride-rider-list" ? 280 : 390, height: height)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now.addingTimeInterval(0.3))
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try SnapshotWriter.save(try #require(bitmap.cgImage), name: name)
        }
    }
}
