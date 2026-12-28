import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// A Zephyr Ride interrupted and offered again: the checkpoint written as it goes, resumed at the same step in ERG, a
/// race only saved, and one continuous ride with a pause once it's saved.
@MainActor
struct RideResumeTests {
    /// Rides `ride` for `seconds` at `watts` on the ride's own clock.
    private func ride(_ ride: ZephyrRideSession, seconds: Int, watts: Double = 220, trainer: MockTrainer) {
        trainer.simulate(power: watts)
        // Past the ride's last second, so a second call carries on the same clock.
        let start = Date.now.addingTimeInterval(Double(ride.recorder.seconds + 1))
        for k in 1...(seconds * 20) { ride.tick(dt: 0.05, now: start.addingTimeInterval(Double(k) * 0.05)) }
    }

    private func workoutRide(_ app: AppSession) throws -> ZephyrRideSession {
        (app.trainer as? MockTrainer)?.connect(MockTrainer.kickr)
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let template = try #require(WorkoutLibrary.template(id: "thr-2x20"))
        app.openZephyrRide(template: template)
        app.startZephyrRide(route: route, workout: RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp,
                                                                physics: app.ridePhysics, route: route, startM: 0))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        return ride
    }

    @Test func theRideWritesACheckpointEveryTenSecondsAndClearsItOnceSaved() throws {
        let store = MemoryRideCheckpointStore()
        let app = AppSession.mock(checkpoints: store)
        let trainer = try #require(app.trainer as? MockTrainer)
        let ride = try workoutRide(app)
        self.ride(ride, seconds: 55, trainer: trainer)
        #expect(store.checkpoint == nil, "under a minute nothing is kept")
        self.ride(ride, seconds: 20, trainer: trainer)
        let checkpoint = try #require(store.checkpoint)
        #expect(checkpoint.recorder.seconds == 70 && checkpoint.player?.position == 70 && checkpoint.template?.id == "thr-2x20")
        ride.markLap()
        self.ride(ride, seconds: 10, trainer: trainer)
        #expect(store.checkpoint?.recorder.seconds == 80 && store.checkpoint?.lapMarks.count == 1)
        ride.finish()
        #expect(store.checkpoint == nil && ride.savedActivity != nil)
    }

    @Test func aCheckpointRoundTripsThroughItsFile() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let ride = try workoutRide(app)
        self.ride(ride, seconds: 200, trainer: trainer)
        ride.shift(up: true)
        ride.markLap()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let checkpoint = ride.checkpoint()
        FileRideCheckpointStore(directory: dir).save(checkpoint)
        let read = try #require(FileRideCheckpointStore(directory: dir).load())
        #expect(read.recorder.power == checkpoint.recorder.power && read.distance == ride.distance && read.climbed == ride.climbed)
        #expect(read.player?.currentIndex == ride.player?.currentIndex && read.player?.position == ride.player?.position)
        #expect(read.lapMarks == ride.lapMarks && read.gears == ride.gears && read.devices == trainer.connectedDevices)
        #expect(read.template == ride.template && read.workoutStartM == 0 && read.routeID == "polder-loop")
        FileRideCheckpointStore(directory: dir).clear()
        #expect(FileRideCheckpointStore(directory: dir).load() == nil)
    }

    @Test func aResumedWorkoutPicksUpAtItsStepInErgWithThatStepsTimeLeft() async throws {
        let first = AppSession.mock()
        let ride = try workoutRide(first)
        self.ride(ride, seconds: 905, trainer: try #require(first.trainer as? MockTrainer))
        let checkpoint = ride.checkpoint()
        let player = try #require(checkpoint.player)

        let store = MemoryRideCheckpointStore(checkpoint)
        let app = AppSession.mock(checkpoints: store)
        let trainer = try #require(app.trainer as? MockTrainer)
        await app.offerUnfinishedRide()
        #expect(app.unfinishedRide?.canResume == true)
        app.resumeUnfinishedRide()
        let resumed = try #require(app.zephyrRide)
        #expect(app.unfinishedRide == nil && app.selectedTab == .zephyrRide && trainer.connectedDevices.contains { $0.kind == .trainer })
        resumed.worldLoading(.ready)
        #expect(resumed.phase == .riding)
        #expect(resumed.player?.currentIndex == player.currentIndex && resumed.player?.timeLeftInInterval == player.timeLeftInInterval)
        #expect(resumed.isErg && trainer.target == resumed.player?.ergWatts && trainer.target != nil, "ERG holds the step's target")
        #expect(abs(resumed.distance - checkpoint.distance) < 0.001 && resumed.recorder.seconds == 905)
        // One ride with a pause: the samples carry on, the clock jumps the time away.
        self.ride(resumed, seconds: 100, trainer: trainer)
        resumed.finish()
        let activity = try #require(resumed.savedActivity)
        #expect(activity.durationSec >= 1005 && (activity.movingSec ?? 1005) == 1005)
        #expect(activity.streams?.power?.count == 1005 && activity.workoutID == "thr-2x20" && store.checkpoint == nil)
    }

    @Test func aRaceCanOnlyBeSavedNotResumed() async throws {
        let first = AppSession.mock()
        let race = RideEvent(id: "test-race", kind: .race, name: "Harbour Crit City", start: .now, routeID: "harbour-crit",
                             laps: 3, fieldSize: 12)
        first.joinEvent(race, penSeconds: 0)
        let ride = try #require(first.zephyrRide)
        ride.worldLoading(.ready)
        self.ride(ride, seconds: 120, watts: 260, trainer: try #require(first.trainer as? MockTrainer))
        let checkpoint = ride.checkpoint()
        #expect(!checkpoint.canResume && checkpoint.summary.isRace)

        let store = MemoryRideCheckpointStore(checkpoint)
        let app = AppSession.mock(checkpoints: store)
        await app.offerUnfinishedRide()
        app.resumeUnfinishedRide()
        #expect(app.zephyrRide == nil && app.unfinishedRide != nil, "a race won't resume")
        app.saveUnfinishedRide()
        let saved = try #require(app.zephyrRide?.savedActivity)
        #expect(saved.eventResult?.eventID == "test-race" && saved.durationSec == 120 && app.zephyrRide?.phase == .finished)
        #expect(app.training.activities.contains { $0.id == saved.id } && store.checkpoint == nil && app.unfinishedRide == nil)
    }

    @Test func aGroupRideRejoinsItsFieldAndAFreeRideItsRoad() async throws {
        let first = AppSession.mock()
        let event = RideEvent(id: "test-group", kind: .groupRide, name: "Coffee Ride", start: .now, routeID: "harbour-crit", laps: 6,
                              band: 1.8...2.3, fieldSize: 12)
        first.joinEvent(event, penSeconds: 0)
        let ride = try #require(first.zephyrRide)
        ride.worldLoading(.ready)
        self.ride(ride, seconds: 90, watts: 160, trainer: try #require(first.trainer as? MockTrainer))
        let app = AppSession.mock(checkpoints: MemoryRideCheckpointStore(ride.checkpoint()))
        await app.offerUnfinishedRide()
        app.resumeUnfinishedRide()
        let resumed = try #require(app.zephyrRide)
        let near = resumed.group.bots.filter { abs($0.distance - resumed.distance) < GroupRide.contactM }.count
        #expect(resumed.event?.kind == .groupRide && near >= 6 && resumed.group.run?.finishM == ride.group.run?.finishM)

        let free = AppSession.mock()
        free.startZephyrRide(route: AppSession.freeRideStart.route)
        let freeRide = try #require(free.zephyrRide)
        freeRide.worldLoading(.ready)
        freeRide.start()
        self.ride(freeRide, seconds: 240, watts: 280, trainer: try #require(free.trainer as? MockTrainer))
        let back = AppSession.mock(checkpoints: MemoryRideCheckpointStore(freeRide.checkpoint()))
        await back.offerUnfinishedRide()
        back.resumeUnfinishedRide()
        let road = try #require(back.zephyrRide)
        #expect(road.freeRide?.traversals == freeRide.freeRide?.traversals && abs(road.distance - freeRide.distance) < 0.001)
        #expect(!road.isErg && road.player == nil)
    }

    @Test func discardingClearsTheCheckpoint() async throws {
        let first = AppSession.mock()
        let ride = try workoutRide(first)
        self.ride(ride, seconds: 70, trainer: try #require(first.trainer as? MockTrainer))
        let store = MemoryRideCheckpointStore(ride.checkpoint())
        let app = AppSession.mock(checkpoints: store)
        await app.offerUnfinishedRide()
        app.discardUnfinishedRide()
        #expect(app.unfinishedRide == nil && store.checkpoint == nil && app.zephyrRide == nil)
    }

    @Test func theCrashVerbParses() {
        #expect(RideScript("300 crash").steps == [RideScript.Step(second: 300, action: .crash)])
    }
}
