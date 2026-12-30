import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Zephyr Ride's flows as a rider meets them in the app: tests ridden in the world, a rest day's ride, the dev script.
@MainActor
struct ZephyrRideFlowTests {
    @Test func aWorkoutNamedForItsLengthSaysWhenIndoorsIsShorter() throws {
        let endurance = try #require(WorkoutLibrary.template(id: "end-60"))
        #expect(Format.indoorLength(endurance) == "48m indoors")
        let threshold = try #require(WorkoutLibrary.templates(in: .threshold).first)
        #expect(Format.indoorLength(threshold) == Format.minutes(threshold.durationMinutes()))
    }

    @Test func routeBadgesShowOnlyWhenSignedIn() throws {
        let signedIn = AppSession.mock(signedIn: true)
        let earned = try #require(signedIn.training.progression.routeBadges.first { $0.isEarned })
        #expect(signedIn.routeBadge(for: earned.id)?.isEarned == true)
        let signedOut = AppSession.mock(signedIn: false)
        #expect(signedOut.routeBadge(for: earned.id) == nil)
    }

    @Test func endingARideLongerThanAMomentAsksFirst() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        #expect(!ride.endNeedsConfirmation, "nothing to lose before it starts")
        ride.worldLoading(.ready)
        trainer.simulate(power: 200)
        ride.start()
        let start = Date.now
        for k in 1...300 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        #expect(!ride.endNeedsConfirmation, "half a minute isn't saved, so it ends at once")
        for k in 301...700 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        #expect(ride.endNeedsConfirmation)
        ride.finish()
        #expect(!ride.endNeedsConfirmation && ride.savedActivity != nil)
    }

    @Test func theSummarysTraceAveragesTheStreamsAndLeavesOutAnEmptyStrap() {
        let seconds = Array(0..<3600)
        let streams = ActivityStreams(time: seconds, power: seconds.map { $0 < 1800 ? 150 : 250 },
                                      heartRate: Array(repeating: 0, count: 3600), altitude: seconds.map { Double($0) / 36 })
        let points = RideTraceChart.points(streams, buckets: 240)
        #expect(points.count == 240)
        #expect(points.first?.power == 150 && points.last?.power == 250)
        #expect(points.allSatisfy { $0.heartRate == nil }, "no strap, no heart-rate line")
        #expect(abs((points.last?.altitude ?? 0) - 99.8) < 0.5)
        #expect(RideTraceChart.points(ActivityStreams(time: [0])).isEmpty)
    }

    @Test func aRampTestRiddenInTheWorldSuggestsAnFTPTheRiderCanSet() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let template = try #require(WorkoutLibrary.template(id: "test-ramp"))
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let matched = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics,
                                   route: route, startM: 0)
        app.startZephyrRide(route: route, workout: matched, template: template)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 300)
        ride.start()
        let start = Date.now
        for k in 1...6000 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        ride.finish()
        // The ramp's FTP is three quarters of the best minute.
        #expect(ride.suggestedFTP == 225)
        #expect(ride.testResults.map(\.label) == ["FTP"])
        ride.acceptSuggestedFTP()
        await eventually { app.training.profile.ftpOverride == 225 }
        #expect(ride.acceptedFTP && app.training.profile.ftpOverride == 225)
    }

    @Test func aPlannedSessionCutShortIsNotCalledDoneOnTheSummary() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        // A key session: only those are called cut short.
        let session = try #require((app.training.todaysSessions + app.training.upcoming)
            .first { $0.kind.isRide && $0.status == .planned && $0.isKey && $0.rideTemplate != nil })
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 150)
        ride.start()
        app.startWorkoutInRide(try #require(session.rideTemplate), session: session)
        let start = Date.now
        for k in 1...3000 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        ride.dropWorkout()
        for k in 3001...4000 { ride.tick(dt: 0.1, now: start.addingTimeInterval(Double(k) * 0.1)) }
        ride.finish()
        let activity = try #require(ride.savedActivity)
        #expect(RideSummaryCard.isCutShort(activity, for: session))
        #expect(RideSummaryCard.planLine(session.title, cutShort: true).contains("cut short"))
    }

    @Test func aRestDaysRideAnywayOpensZephyrRideWhereTheWorldRenders() {
        let app = AppSession.mock()
        app.rideAnyway()
        #expect(app.selectedTab == .zephyrRide)
        #expect(app.ride == nil && app.zephyrRideWorkout == nil)
    }

    @Test func aRideScriptPlaysItsStepsInOrderOnceTheyreDue() {
        var script = RideScript("30 workout today; 600 free; 900 partner tempo; 1200 end; fit /tmp/ride.fit; done; 5 nonsense")
        #expect(script.due(at: 29).isEmpty)
        #expect(script.due(at: 30) == [.workout("today")])
        #expect(script.due(at: 899) == [.freeRide])
        #expect(script.due(at: 5000) == [.partner(.tempo), .end, .fit(URL(fileURLWithPath: "/tmp/ride.fit")), .done])
        #expect(script.isEmpty)
    }
}
