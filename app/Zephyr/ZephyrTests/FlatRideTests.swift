import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Zephyr Ride without Zephyr World: the flat ride view, and the ride carrying on without any 3D view.
@MainActor
struct FlatRideTests {
    /// The ride screen as a window shows it, so its appearance runs as it does in the app.
    private func host(_ app: AppSession, width: CGFloat = 1280, height: CGFloat = 820) -> NSHostingView<AnyView> {
        let ride = app.zephyrRide!
        let host = NSHostingView(rootView: AnyView(RideScreen(ride: ride).environment(app).environment(\.colorScheme, .light)))
        host.frame = CGRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        return host
    }

    private func tick(_ ride: ZephyrRideSession, seconds: Int, from start: inout Date) {
        for _ in 0..<(seconds * 10) {
            start = start.addingTimeInterval(0.1)
            ride.tick(dt: 0.1, now: start)
        }
    }

    @Test func aRideWithoutTheWorldRidesItsWorkoutAndRecords() throws {
        #expect(!RideScreen.worldAvailable)
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let ride = try #require(app.zephyrRide)
        #expect(!ride.isWorldReady)
        // Shown, the flat view has no world to wait for: the ride is ready at once.
        _ = host(app)
        #expect(ride.isWorldReady)

        trainer.simulate(power: 220)
        ride.start()
        var clock = Date.now
        tick(ride, seconds: 30, from: &clock)
        // Riding free the road sets the resistance.
        #expect(trainer.grade != nil && trainer.target == nil)
        app.startWorkoutInRide(template)
        tick(ride, seconds: 30, from: &clock)
        // In ERG the workout does.
        #expect(trainer.target != nil && trainer.grade == nil)
        ride.toggleErg()
        tick(ride, seconds: 10, from: &clock)
        #expect(trainer.grade != nil && trainer.target == nil)
        // Starting the workout began a lap; the rider's own is the third.
        ride.markLap()
        tick(ride, seconds: 30, from: &clock)
        #expect(ride.lapCount == 3)
        ride.finish()
        let activity = try #require(ride.savedActivity)
        let fit = FITEncoder.encode(activity)
        #expect(Array(fit[8..<12]) == Array(".FIT".utf8))
    }

    @Test func aStalledWorldGivesWayToTheFlatViewAndTheRideStarts() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let ride = try #require(app.zephyrRide)
        ride.start()
        #expect(ride.phase == .ready && ride.startsWhenReady)
        ride.worldLoading(.ready)
        #expect(ride.phase == .riding)
    }

    @Test func theRiderCanChooseTheFlatViewInSettings() throws {
        let defaults = try #require(UserDefaults(suiteName: "zephyr.tests.flat.\(UUID().uuidString)"))
        #expect(!ZephyrPreferences.ridesFlat(in: defaults))
        #expect(RideScreen.opensWorld(available: true, prefersFlat: ZephyrPreferences.ridesFlat(in: defaults)))
        defaults.set(true, forKey: ZephyrPreferences.Key.ridesFlat)
        // Chosen, a ride opens flat even with Zephyr World there; without the world it's flat either way.
        #expect(!RideScreen.opensWorld(available: true, prefersFlat: ZephyrPreferences.ridesFlat(in: defaults)))
        #expect(!RideScreen.opensWorld(available: false, prefersFlat: false))
    }

    @Test func theFlatViewRenders() throws {
        for (name, workout, layout) in [("flat-ride-workout", true, RideHUDLayout.advanced), ("flat-ride-free", false, .advanced),
                                        ("flat-ride-simple", true, .simple)] {
            let app = AppSession.mock()
            let trainer = try #require(app.trainer as? MockTrainer)
            app.startZephyrRide(route: AppSession.freeRideStart.route)
            let ride = try #require(app.zephyrRide)
            ride.worldLoading(.ready)
            trainer.simulate(power: 240)
            ride.start()
            if workout { app.startWorkoutInRide(try #require(WorkoutLibrary.templates(in: .threshold).first)) }
            var clock = Date.now
            tick(ride, seconds: 90, from: &clock)
            ride.second()
            MinimapBackdrop.prepare()
            RideMinimap(route: ride.route, distance: ride.distance, style: .flat).prepareGround(size: CGSize(width: 1000, height: 600))
            let view = FlatRideView(ride: ride, showsWorkouts: .constant(false), isFullScreen: false,
                                    layout: layout)
            let renderer = ImageRenderer(content: view.environment(app).environment(\.colorScheme, .light).frame(width: 1280, height: 820))
            renderer.scale = 1
            RunLoop.main.run(until: .now.addingTimeInterval(0.3))
            try SnapshotWriter.save(try #require(renderer.cgImage), name: name)
        }
    }

    @Test func anEventsArchLinesAndPenShowInTheFlatView() throws {
        let app = AppSession.mock()
        let event = RideEvent(id: "flat-race", kind: .race, name: "Harbour Crit City", start: .now.addingTimeInterval(20),
                              routeID: "harbour-crit", laps: 2, fieldSize: 24)
        app.joinEvent(event, penSeconds: 20)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        let run = try #require(ride.group.run)
        let course = EventCourseLayout(run: run, route: ride.route, riders: ride.group.riders.count)
        // A loop crit: one Start · Finish arch over its line, the field in the pen behind it.
        #expect(course.gates.map(\.arch) == [.startFinish])
        let pen = try #require(course.pen)
        #expect(ride.group.riders.allSatisfy { pen.contains($0.distance) || $0.distance >= run.startM - 1 })
        MinimapBackdrop.prepare()
        RideMinimap(route: ride.route, distance: ride.distance, style: .flat).prepareGround(size: CGSize(width: 1000, height: 600))
        let view = FlatRideView(ride: ride, showsWorkouts: .constant(false), isFullScreen: false, layout: .advanced)
        let renderer = ImageRenderer(content: view.environment(app).environment(\.colorScheme, .light).frame(width: 1280, height: 820))
        renderer.scale = 1
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        try SnapshotWriter.save(try #require(renderer.cgImage), name: "flat-ride-race-pen")
    }
}
