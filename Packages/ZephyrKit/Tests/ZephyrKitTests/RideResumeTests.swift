import Foundation
import Testing
@testable import ZephyrKit

/// What a ride's checkpoint carries through the app closing: the workout at its step, the recording with a pause, the
/// free ride's road and the field rejoined round you.
struct RideResumeTests {
  init() { TestCatalog.load() }

  @Test func aWorkoutPlayerRoundTripsAtItsStepWithItsTimeLeft() throws {
    let template = try #require(WorkoutLibrary.template(id: "thr-2x20"))
    var player = WorkoutPlayer(template: template, ftp: 250)
    player.advance(by: 900)
    player.extendInterval()
    player.adjustIntensity(by: 0.05)
    player.toggleErg()
    let restored = try JSONDecoder().decode(WorkoutPlayer.self, from: JSONEncoder().encode(player))
    #expect(restored.currentIndex == player.currentIndex && restored.position == 900 && restored.elapsed == 900)
    #expect(restored.timeLeftInInterval == player.timeLeftInInterval && restored.totalSec == player.totalSec)
    #expect(restored.targetWatts == player.targetWatts && restored.isErgPaused)
  }

  @Test func aResumedRecordingIsOneRideWithAPause() throws {
    let start = Date(timeIntervalSince1970: 1_767_000_000)
    var recorder = RideRecorder(startDate: start)
    for _ in 0..<300 { recorder.record(power: 200, heartRate: 130, cadence: 90) }
    recorder = try JSONDecoder().decode(RideRecorder.self, from: JSONEncoder().encode(recorder))
    recorder.resume(at: start.addingTimeInterval(420))
    for _ in 0..<300 { recorder.record(power: 200, heartRate: 130, cadence: 90) }
    #expect(recorder.seconds == 600 && recorder.elapsedSec == 720)
    let activity = recorder.activity(name: "Ride", sessionID: nil, ftp: 250, profile: AthleteProfile())
    #expect(activity.durationSec == 720 && activity.movingSec == 600)
    #expect(activity.streams?.time[299] == 299 && activity.streams?.time[300] == 420 && activity.streams?.time.last == 719)
    // The load counts the riding, not the pause.
    var straight = RideRecorder(startDate: start)
    for _ in 0..<600 { straight.record(power: 200, heartRate: 130, cadence: 90) }
    let tss = straight.activity(name: "Ride", sessionID: nil, ftp: 250, profile: AthleteProfile()).tss
    #expect(activity.tss == tss)
  }

  @Test func aResumedRideWritesItsPauseAsATimerStopAndStart() throws {
    let start = Date(timeIntervalSince1970: 1_767_000_000)
    var recorder = RideRecorder(startDate: start)
    for _ in 0..<300 { recorder.record(power: 200, heartRate: 130, cadence: 90) }
    recorder.resume(at: start.addingTimeInterval(420))
    for _ in 0..<300 { recorder.record(power: 200, heartRate: 130, cadence: 90) }
    var activity = recorder.activity(name: "Ride", sessionID: nil, ftp: 250, profile: AthleteProfile())
    activity.laps = recorder.laps(at: [450])
    let file = try FITEncoderTests.Reader(FITEncoder.encode(activity))
    let t0 = UInt64(FITEncoder.timestamp(start))
    let records = file.all(20)
    #expect(records.count == 600 && records[299][253] == t0 + 299 && records[300][253] == t0 + 420)
    let timer = file.all(21).filter { $0[0] == 0 }
    #expect(timer.map { $0[253] } == [t0, t0 + 300, t0 + 420, t0 + 720])
    #expect(timer.map { $0[1] } == [0, 4, 0, 4], "start, stop at the gap, start after it, stop at the end")
    let session = try #require(file.all(18).first)
    #expect(session[7] == 720_000 && session[8] == 600_000, "elapsed with the pause, timer without")
    let laps = file.all(19)
    #expect(laps.count == 2 && laps[1][2] == t0 + 570 && laps[0][7] == 570_000 && laps[0][8] == 450_000)
  }

  @Test func aFreeRideResumesOnTheRoadItHadTaken() {
    var ride = FreeRide(start: Traversal(road: WorldMap.aeolia.roads[0].id, forward: true))
    ride.turn = .left
    while ride.traversals.count < 4 { ride.extendIfNeeded(at: ride.route.lengthM - 10) }
    let resumed = FreeRide(traversals: ride.traversals)
    #expect(resumed.traversals == ride.traversals && abs(resumed.route.lengthM - ride.route.lengthM) < 0.01)
  }

  @Test func aGroupRideRejoinsTheFieldWhereYouLeftOff() throws {
    let route = try #require(RouteLibrary.route(id: "harbour-crit"))
    let event = RideEvent(id: "test", kind: .groupRide, name: "Coffee Ride", start: .now, routeID: "harbour-crit", laps: 6,
                          band: 1.8...2.3, fieldSize: 20)
    let fresh = GroupRide(event: event, route: route, yourKg: 72, yourFTP: 240, at: 0, seed: 7)
    var group = fresh
    group.rejoin(at: 5_000, time: 600)
    #expect(group.you.distance == 5_000 && group.time == 600)
    let gaps = zip(fresh.riders, group.riders).map { $1.distance - $0.distance }
    #expect(gaps.allSatisfy { abs($0 - 5_000) < 0.001 }, "everyone placed round you as at the start")
    #expect(group.run?.finishM == fresh.run?.finishM, "the event's line stays where it was")
  }
}
