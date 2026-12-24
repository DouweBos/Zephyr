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

  @Test func fitnessRisesWithLoadAndFormDropsAfterHardDays() {
    let start = Calendar.training.startOfDay(for: Date(timeIntervalSince1970: 1_750_000_000))
    let activities = (0..<14).map { day in
      Activity(id: "\(day)", source: .zephyr, name: "R", sport: .ride,
               startDate: start.addingTimeInterval(Double(day) * 86_400 + 3600), durationSec: 3600, tss: 100)
    }
    let series = FitnessModel.series(activities: activities, from: start, through: start.addingTimeInterval(13 * 86_400))
    #expect(series.count == 14)
    #expect(series.last!.fitness > series.first!.fitness)
    #expect(series.last!.fatigue > series.last!.fitness)
    #expect(series.last!.form < 0)
    #expect(FormState(form: -40) == .overreaching)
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

  @Test func criticalPowerRecoversModelParameters() {
    let cp = 280.0, wPrime = 20_000.0
    let curve = Dictionary(uniqueKeysWithValues: [180, 300, 600, 900, 1200].map { ($0, cp + wPrime / Double($0)) })
    let estimate = CriticalPower.estimate(curve: curve)
    #expect(estimate.method == .criticalPower)
    #expect(abs(estimate.criticalPower - cp) < 1)
    #expect(abs(estimate.wPrime - wPrime) < 200)
    #expect(estimate.eFTP == (cp * 0.95).rounded())
  }

  @Test func criticalPowerFallsBackToTwentyMinutes() {
    #expect(CriticalPower.estimate(curve: [1200: 300]).method == .twentyMinute)
    #expect(CriticalPower.estimate(curve: [1200: 300]).eFTP == 279)
    #expect(CriticalPower.estimate(curve: [:]).method == .insufficientData)
  }

  @Test func fixturesGiveARealisticEFTP() {
    let activities = Fixtures.activities()
    let curve = PowerCurve.curve(for: activities, since: .now.addingTimeInterval(-90 * 86_400))
    let estimate = CriticalPower.estimate(curve: curve)
    #expect(estimate.eFTP > 230 && estimate.eFTP < 300)
  }

  @Test func powerZonesAreContiguous() {
    for (a, b) in zip(PowerZones.all, PowerZones.all.dropFirst()) { #expect(a.upper == b.lower) }
    #expect(PowerZones.zone(forFraction: 0.9).name == "Tempo" && PowerZones.zone(forFraction: 0.91).name == "Threshold")
    #expect(PowerZones.watts(for: PowerZones.all[1], ftp: 250) == 140...189)
  }
}
