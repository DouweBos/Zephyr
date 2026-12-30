import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Watching the rest of a race after your line: the recording stops at the line, the trainer spins easy, the camera
/// follows who you pick, the phone is told, and the last rider in ends it.
@MainActor
struct RaceWatchAppTests {
    private func race(field: Int) -> RideEvent {
        RideEvent(id: "watch-race", kind: .race, name: "Harbour Crit City", start: .now.addingTimeInterval(300), routeID: "harbour-crit",
                  laps: 1, fieldSize: field)
    }

    /// Rides hard to the line and `after` seconds past it; returns the ride and the clock the ticks are on.
    private func finishedRace(_ app: AppSession, field: Int, after: Int) throws -> (ZephyrRideSession, Date) {
        let trainer = try #require(app.trainer as? MockTrainer)
        app.joinEvent(race(field: field), penSeconds: 0)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        trainer.simulate(power: app.training.ftp * 1.6)
        var clock = Date.now
        for _ in 0..<(1800 * 20) {
            clock = clock.addingTimeInterval(0.05)
            ride.tick(dt: 0.05)
            if let line = ride.eventFinishedSec, ride.seconds >= line + after { break }
        }
        return (ride, clock)
    }

    private func ride(_ ride: ZephyrRideSession, seconds: Int, clock: inout Date) {
        for _ in 0..<(seconds * 20) where ride.phase == .riding {
            clock = clock.addingTimeInterval(0.05)
            ride.tick(dt: 0.05)
        }
    }

    @Test func theRecordingStopsAtTheLineAndTheTrainerSpinsEasy() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let (ride, start) = try finishedRace(app, field: 20, after: 8)
        var clock = start
        let line = try #require(ride.eventFinishedSec)
        let past = ride.ridden
        #expect(ride.seconds == line + 8 && ride.canWatch)
        ride.setCamera(.firstPerson)
        ride.watchRace()
        // Back to the line, and nothing more is recorded while you watch, however hard you pedal.
        #expect(ride.isWatching && ride.seconds == line)
        #expect(trainer.grade == 0 && trainer.target == nil && trainer.draft == 0)
        trainer.simulate(power: 320)
        self.ride(ride, seconds: 30, clock: &clock)
        #expect(ride.seconds == line && trainer.grade == 0)
        #expect(ride.scriptSecond == line + 8 + 30)
        // Not through another rider's eyes: the chase, and the rider's eye can't be picked.
        #expect(ride.worldCamera == .chase)
        ride.setCamera(.drone)
        ride.setCamera(.firstPerson)
        #expect(ride.camera == .drone)
        // The phone is told who's watched.
        let status = try #require(ride.watchStatus)
        #expect(status.riderName != nil && ride.remoteStatus.event?.watching?.riderName == status.riderName)
        ride.togglePause()
        #expect(!ride.isPaused)
        ride.stopWatching()
        let activity = try #require(ride.savedActivity)
        #expect(ride.phase == .finished && !ride.showsWorldOverlays)
        #expect(activity.durationSec == line && activity.streams?.power?.count == line)
        // The distance stops at the line, short of the 8 s ridden past it.
        #expect((activity.distanceM ?? 0) < past - 20 && (activity.distanceM ?? 0) > past - 200)
        #expect(activity.eventResult?.place != nil)
        ride.setCamera(.chase)
    }

    @Test func theCameraFollowsWhoYouPickAndTheFieldDrawnGathersRoundThem() throws {
        let app = AppSession.mock()
        let (ride, start) = try finishedRace(app, field: 30, after: 0)
        var clock = start
        ride.watchRace(.rival)
        // No rivals picked: the leader.
        let racing = (ride.watchStatus?.rows ?? []).filter { $0.seconds == nil && !$0.isYou }
        #expect(ride.watchStatus?.target == .leader && ride.watchedRiderID == racing.first?.id)
        let last = try #require(racing.last)
        ride.watchRace(.rider(last.id))
        #expect(ride.watchedRiderID == last.id && ride.riders.contains { $0?.id == last.id })
        #expect(ride.watchStatus?.rows.first(where: \.isWatched)?.id == last.id)
        ride.watchStep(ahead: true)
        #expect(ride.watchedRiderID != last.id && ride.watchStatus?.target == .rider(ride.watchedRiderID ?? -1))
        ride.watchRace(.nextToFinish)
        // Checked before riding on: a rider who crosses the line meanwhile is rightly held on camera.
        #expect(ride.watchStatus?.rows.first { $0.id == ride.watchedRiderID }?.seconds == nil, "still on the road")
        self.ride(ride, seconds: 2, clock: &clock)
        #expect(ride.watchStatus?.target == .nextToFinish)
        var script = RideScript("400 watch leader; 410 watch rival; 420 watch Ines; 430 watch done; 440 watch")
        #expect(script.due(at: 440) == [.watch("leader"), .watch("rival"), .watch("Ines"), .watch("done")])
        // Waiting for the line puts the watch and what follows back, in order.
        var waiting = RideScript("10 watch leader; 10 lap")
        let due = waiting.due(at: 10)
        for action in due.reversed() { waiting.postpone(action, to: 11) }
        #expect(waiting.due(at: 10).isEmpty && waiting.due(at: 11) == due)
    }

    @Test func theLastRiderInEndsTheWatchWithTheWholeResult() throws {
        let app = AppSession.mock()
        let (ride, start) = try finishedRace(app, field: 10, after: 0)
        var clock = start
        ride.watchRace()
        self.ride(ride, seconds: 1800, clock: &clock)
        #expect(ride.phase == .finished)
        let result = try #require(ride.savedActivity?.eventResult)
        #expect(result.rows.allSatisfy { $0.seconds != nil })
    }

    @Test func noWatchBeforeTheLineNorOutsideARace() throws {
        let app = AppSession.mock()
        app.joinEvent(race(field: 12), penSeconds: 0)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        #expect(!ride.canWatch)
        ride.watchRace()
        #expect(!ride.isWatching)
    }
}
