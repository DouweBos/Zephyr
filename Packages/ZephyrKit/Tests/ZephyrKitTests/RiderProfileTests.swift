import Foundation
import Testing
@testable import ZephyrKit

struct RiderProfileTests {
  init() { TestCatalog.load() }

  let now = Date(timeIntervalSince1970: 1_767_000_000)
  var lastWeek: Date { now.addingTimeInterval(-7 * 86_400) }

  /// Bests in watts for 5 s, 1 min, 5 min and 20 min, all ridden last week.
  func profile(_ sprint: Double, _ minute: Double, _ five: Double, _ twenty: Double, kg: Double = 70,
               ftp: Double? = nil, date: Date? = nil) -> RiderProfile {
    let date = date ?? lastWeek
    let bests: [PowerDimension: (watts: Double, date: Date)] = [
      .neuromuscular: (sprint, date), .anaerobic: (minute, date), .map: (five, date), .ftp: (twenty, date),
    ]
    return RiderProfile.assess(bests: bests, weightKg: kg, ftp: ftp, now: now)
  }

  @Test func eachTypeFromItsCurve() {
    let sprinter = profile(1_550, 620, 330, 290)
    #expect(sprinter.type == .sprinter)
    #expect(sprinter.strengths.first == .neuromuscular && sprinter.limiter != .neuromuscular)

    let puncheur = profile(1_100, 680, 400, 300)
    #expect(puncheur.type == .puncheur)
    #expect(puncheur.strengths.first == .anaerobic)

    let climber = profile(900, 500, 330, 295, kg: 58)
    #expect(climber.type == .climber)
    #expect(climber.limiter == .neuromuscular)

    let timeTrialist = profile(1_100, 600, 410, 378, kg: 82)
    #expect(timeTrialist.type == .timeTrialist)
    #expect(timeTrialist.strengths.contains(.ftp))

    // Every dimension near the middle of Coggan's table.
    let allrounder = profile(18.2 * 70, 8.8 * 70, 5.2 * 70, 4.4 / 0.93 * 70)
    #expect(allrounder.type == .allrounder)
    #expect(allrounder.strengths.isEmpty && allrounder.confidence == .high)
  }

  @Test func scoresPlaceWattsPerKgOnCogganTable() {
    let untrained = profile(11.26 * 70, 6.10 * 70, 2.74 * 70, 2.22 / 0.93 * 70)
    #expect(untrained.scores.allSatisfy { $0.score == 0 })
    let champion = profile(25.18 * 70, 11.50 * 70, 7.60 * 70, 6.60 / 0.93 * 70)
    #expect(champion.scores.allSatisfy { $0.score == 100 })
    let beyond = profile(30 * 70, 6 * 70, 2 * 70, 2 * 70)
    #expect(beyond.score(.neuromuscular)?.score == 100 && beyond.score(.map)?.score == 0, "shown scores clamp")
  }

  @Test func aHeavySprinterIsASprinterThoughHisWattsPerKgAreMidTable() {
    let heavy = profile(1_600, 750, 360, 320, kg: 95)
    #expect(heavy.type == .sprinter)
    let sprint = try? #require(heavy.score(.neuromuscular))
    #expect((sprint?.score ?? 100) < 50, "mid-table in W/kg")
    #expect((sprint?.ratioToFTP ?? 0) > 5, "but over five times his FTP")
  }

  @Test func theSameShapeIsAClimberWhenLightAndATimeTrialistWhenHeavy() {
    let perKg = (sprint: 13.4, minute: 7.3, five: 5.0, twenty: 4.6)
    func at(_ kg: Double) -> RiderType? {
      profile(perKg.sprint * kg, perKg.minute * kg, perKg.five * kg, perKg.twenty * kg, kg: kg).type
    }
    #expect(at(60) == .climber)
    #expect(at(82) == .timeTrialist)
  }

  @Test func notEnoughDataSaysWhichEffortsWouldCompleteIt() {
    let date = lastWeek
    let noSprint = RiderProfile.assess(
      bests: [.anaerobic: (600, date), .map: (350, date), .ftp: (300, date)], weightKg: 70, ftp: nil, now: now)
    #expect(!noSprint.isComplete && noSprint.type == nil && noSprint.missing == [.neuromuscular])
    #expect(noSprint.limiter == nil)

    // A 5-second best of twice FTP came from riding along, not sprinting.
    let soft = profile(560, 600, 350, 300)
    #expect(soft.missing == [.neuromuscular])

    // A 20-minute best well under the rider's FTP wasn't all-out.
    let easyTwenty = profile(1_200, 600, 350, 220, ftp: 280)
    #expect(easyTwenty.missing.contains(.ftp))
  }

  @Test func onlyTheLast90DaysCount() {
    func ride(_ daysAgo: Double, _ curve: [Int: Double]) -> Activity {
      Activity(id: "r\(daysAgo)", source: .zephyr, name: "Ride", sport: .ride,
               startDate: now.addingTimeInterval(-daysAgo * 86_400), durationSec: 3_600, meanMax: curve)
    }
    let old = ride(120, [5: 1_500, 60: 700, 300: 380, 1200: 330])
    let recent = ride(10, [60: 600, 300: 350, 1200: 300])
    let result = RiderProfile.assess(activities: [old, recent], weightKg: 70, ftp: nil, now: now)
    #expect(result.missing == [.neuromuscular], "the 120-day-old sprint is outside the window")
    #expect(result.score(.ftp)?.watts == 300 * FitnessTest.twentyMinuteFactor)
  }

  @Test func oldBestsAndCloseCallsLowerTheConfidence() {
    let fresh = profile(1_550, 620, 330, 290)
    let stale = profile(1_550, 620, 330, 290, date: now.addingTimeInterval(-60 * 86_400))
    #expect(fresh.type == .sprinter && fresh.confidence == .high)
    #expect(stale.type == .sprinter && stale.confidence == .moderate, "bests older than six weeks")
    // Sprint and anaerobic nearly level: a sprinter, barely.
    let close = profile(1_500, 700, 330, 290)
    #expect(close.type == .sprinter && close.confidence == .low)
  }

  @Test func eachLimiterTrainsItsFocus() {
    #expect(PowerDimension.neuromuscular.focus == .anaerobic)
    #expect(PowerDimension.anaerobic.focus == .anaerobic)
    #expect(PowerDimension.map.focus == .vo2max)
    #expect(PowerDimension.ftp.focus == .threshold)
    #expect(TrainingBias.none.leaning(on: .vo2max).amount(.vo2max) == 1)
    var own = TrainingBias()
    own.setAmount(-1, for: .vo2max)
    #expect(own.leaning(on: .vo2max) == own, "the rider's own nudge on that focus wins")
    #expect(TrainingBias.none.leaning(on: .strength) == .none)
  }
}
