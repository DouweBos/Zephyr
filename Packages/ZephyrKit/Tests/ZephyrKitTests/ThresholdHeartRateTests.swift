import Foundation
import Testing
@testable import ZephyrKit

struct ThresholdHeartRateTests {
  @Test func theTwentyMinuteTestsLastTwentyMinutesSetThresholdHR() throws {
    // Warm-up, the 20-minute effort, cool-down; heart rate climbs through the effort.
    let power = Array(repeating: 150.0, count: 900) + Array(repeating: 300.0, count: 1200) + Array(repeating: 100.0, count: 600)
    let heart = Array(repeating: 120.0, count: 900) + (0..<1200).map { 160 + Double($0) / 1200 * 20 }
      + Array(repeating: 130.0, count: 600)
    #expect(FitnessTest.ftp20.thresholdHeartRate(power: power, heartRate: heart) == 170)
    let results = FitnessTest.ftp20.results(from: power, heartRate: heart)
    #expect(results.map(\.label) == ["FTP", "Threshold HR"])
    #expect(results.last?.formatted == "170 bpm")

    // Without heart rate, or for a ramp, there's none.
    #expect(FitnessTest.ftp20.thresholdHeartRate(power: power, heartRate: []) == nil)
    #expect(FitnessTest.ftp20.thresholdHeartRate(power: power, heartRate: Array(repeating: 0, count: power.count)) == nil)
    #expect(FitnessTest.ramp.thresholdHeartRate(power: power, heartRate: heart) == nil)
  }
}
