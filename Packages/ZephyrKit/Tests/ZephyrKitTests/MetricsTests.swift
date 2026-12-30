import Foundation
import Testing
@testable import ZephyrKit

struct MetricsTests {
  init() { TestCatalog.load() }

  @Test func steadyHourAtFTPIsOneHundredTSS() {
    let power = Array(repeating: 250.0, count: 3600)
    let np = TrainingLoad.normalizedPower(power)!
    #expect(abs(np - 250) < 0.01)
    #expect(abs(TrainingLoad.tss(durationSec: 3600, normalizedPower: np, ftp: 250) - 100) < 0.01)
  }

  @Test func variablePowerHasHigherNormalizedThanAverage() {
    let power = (0..<1800).map { $0 % 60 < 30 ? 400.0 : 100.0 }
    let np = TrainingLoad.normalizedPower(power)!
    #expect(np > 250)
  }

  @Test func heartRateFallbackWhenNoPower() {
    let activity = Activity(id: "a", source: .strava, name: "Ride", sport: .ride, startDate: .now, durationSec: 3600, avgHeartRate: 150)
    let (scored, method) = TrainingLoad.score(activity, ftp: 250, profile: Fixtures.athlete)
    #expect(method == .heartRate)
    #expect((scored.tss ?? 0) > 50 && (scored.tss ?? 0) < 100)
  }

  @Test func meanMaxFindsBestWindow() {
    var power = Array(repeating: 150.0, count: 1200)
    for i in 300..<600 { power[i] = 320 }
    let curve = PowerCurve.meanMax(power)
    #expect(curve[300] == 320)
    #expect(curve[1] == 320)
    #expect(curve[1200]! < 320)
    #expect(curve[1800] == nil)
  }

  @Test func powerZonesAreContiguous() {
    for (a, b) in zip(PowerZones.all, PowerZones.all.dropFirst()) { #expect(a.upper == b.lower) }
    #expect(PowerZones.zone(forFraction: 0.9).name == "Tempo" && PowerZones.zone(forFraction: 0.91).name == "Threshold")
    #expect(PowerZones.watts(for: PowerZones.all[1], ftp: 250) == 140...189)
  }
}
