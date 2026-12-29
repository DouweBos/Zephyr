import Foundation
import Testing
@testable import ZephyrKit

struct HeartRateZonesTests {
  let start = Date(timeIntervalSince1970: 1_780_000_000)

  @Test func heartRateTimeInZonesIsSummedAndRidesWithoutPowerCountByHeartRateAlone() {
    // Power and heart rate: both zone sets.
    let both = Activity(id: "b", source: .zephyr, name: "Ride", sport: .ride, startDate: start, durationSec: 120,
                        streams: ActivityStreams(time: Array(0..<120), power: Array(repeating: 150, count: 120),
                                                 heartRate: Array(repeating: 140, count: 60) + Array(repeating: 175, count: 60)))
    // Heart rate only, done as a planned threshold session: no guessing into power zones.
    let heartOnly = Activity(id: "h", source: .strava, name: "Ride", sport: .ride, startDate: start, durationSec: 3600,
                             avgHeartRate: 155)
    let planned = [WorkoutStep(kind: .steady, durationSec: 3600, powerLow: 1.0)]
    let power = TrainingSummary.timeInZones([both, heartOnly], ftp: 250) { $0.id == "h" ? planned : nil }
    #expect(power == [2: 120])
    let heart = TrainingSummary.timeInHeartRateZones([both, heartOnly], thresholdHR: 170)
    // 140/170 = 0.82 → Z2; 175/170 → Z5; 155/170 = 0.91 → Z3.
    #expect(heart == [2: 60, 5: 60, 3: 3600])

    // Neither power nor heart rate: the planned steps still count.
    let bare = Activity(id: "x", source: .strava, name: "Ride", sport: .ride, startDate: start, durationSec: 3600)
    #expect(TrainingSummary.timeInZones([bare], ftp: 250) { _ in planned } == [4: 3600])
    #expect(TrainingSummary.timeInHeartRateZones([bare], thresholdHR: 170).isEmpty)
  }
}
