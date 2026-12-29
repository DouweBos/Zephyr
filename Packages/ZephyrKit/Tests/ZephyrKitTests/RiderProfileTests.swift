import Foundation
import Testing
@testable import ZephyrKit

struct RiderProfileTests {
  init() { TestCatalog.load() }

  let now = Date(timeIntervalSince1970: 1_767_000_000)
  var lastWeek: Date { now.addingTimeInterval(-7 * 86_400) }

  /// Bests in watts for 5 s, 1 min, 5 min and 20 min, all ridden last week.
  func profile(_ sprint: Double, _ minute: Double, _ five: Double, _ twenty: Double, kg: Double = 70,
               ftp: Double? = nil, date: Date? = nil, sex: Sex? = nil,
               handSetFTP: (watts: Double, date: Date)? = nil) -> RiderProfile {
    let date = date ?? lastWeek
    let bests: [PowerDimension: (watts: Double, date: Date)] = [
      .neuromuscular: (sprint, date), .anaerobic: (minute, date), .map: (five, date), .ftp: (twenty, date),
    ]
    return RiderProfile.assess(bests: bests, weightKg: kg, ftp: ftp, sex: sex, handSetFTP: handSetFTP, now: now)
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

  @Test func womenReadAgainstTheWomensTable() {
    let untrained = profile(9.29 * 60, 5.03 * 60, 2.26 * 60, 1.83 / 0.93 * 60, kg: 60, sex: .female)
    #expect(untrained.sex == .female && untrained.scores.allSatisfy { $0.score == 0 })
    let champion = profile(19.42 * 60, 9.29 * 60, 6.74 * 60, 5.69 / 0.93 * 60, kg: 60, sex: .female)
    #expect(champion.scores.allSatisfy { $0.score == 100 })
    let sameWatts = profile(800, 400, 250, 220, kg: 60)
    let asWoman = profile(800, 400, 250, 220, kg: 60, sex: .female)
    #expect(sameWatts.sex == .male, "the men's table by default")
    #expect(zip(asWoman.scores, sameWatts.scores).allSatisfy { $0.rawScore > $1.rawScore + 10 })
  }

  @Test func sustainedPowerPerKgAgainstPerKgToTheZeroPointThreeTwoDecidesClimberOrTimeTrialist() {
    // W/kg and W·kg^-0.32 read the same at the reference adult's mass: 73 kg for men, 60 kg for women.
    #expect(RiderProfile.sustainedType(ftpWatts: 300, weightKg: 72, sex: .male) == .climber)
    #expect(RiderProfile.sustainedType(ftpWatts: 300, weightKg: 74, sex: .male) == .timeTrialist)
    #expect(RiderProfile.sustainedType(ftpWatts: 230, weightKg: 59, sex: .female) == .climber)
    #expect(RiderProfile.sustainedType(ftpWatts: 230, weightKg: 62, sex: .female) == .timeTrialist)
    let perKg = (sprint: 13.4, minute: 7.3, five: 5.0, twenty: 4.6)
    func at(_ kg: Double, _ sex: Sex?) -> RiderType? {
      profile(perKg.sprint * kg, perKg.minute * kg, perKg.five * kg, perKg.twenty * kg, kg: kg, sex: sex).type
    }
    #expect(at(66, nil) == .climber && at(66, .female) == .timeTrialist)
  }

  @Test func aHandSetFTPIsTheThresholdOnlyWhenNewerThanTheTwentyMinuteBest() {
    let newer = profile(1_200, 600, 350, 300, handSetFTP: (310, now.addingTimeInterval(-86_400)))
    #expect(newer.score(.ftp)?.watts == 310 && newer.score(.ftp)?.isHandSet == true)
    #expect(newer.score(.map)?.ratioToFTP == 350.0 / 310.0, "every dimension reads against it")
    let older = profile(1_200, 600, 350, 300, handSetFTP: (310, now.addingTimeInterval(-30 * 86_400)))
    #expect(older.score(.ftp)?.watts == 300 * FitnessTest.twentyMinuteFactor && older.score(.ftp)?.isHandSet == false)
    let noBest = RiderProfile.assess(bests: [.neuromuscular: (1_200, lastWeek)], weightKg: 70, ftp: 310,
                                     handSetFTP: (310, now.addingTimeInterval(-60 * 86_400)), now: now)
    #expect(noBest.score(.ftp)?.isHandSet == true && !noBest.missing.contains(.ftp), "it fills a missing threshold")
    // Below 90% of the known FTP the 20-minute best wasn't all-out; a newer hand-set FTP is never held to that.
    let easyTwenty = profile(1_200, 600, 350, 220, ftp: 300, handSetFTP: (300, now.addingTimeInterval(-86_400)))
    #expect(!easyTwenty.missing.contains(.ftp))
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

  @Test func trainMyLimiterEndsWithItsBlockAndSaysSo() {
    var rider = Fixtures.athlete
    let blockEnd = now.addingTimeInterval(14 * 86_400)
    rider.trainsLimiter = true
    rider.limiterFocus = .vo2max
    rider.limiterUntil = blockEnd
    #expect(rider.limiter(on: now) == .vo2max)
    #expect(rider.limiter(on: blockEnd) == nil, "weeks from the next block plan without it")
    let early = rider.endLimiterIfBlockOver(today: now)
    #expect(!early)
    let ended = rider.endLimiterIfBlockOver(today: blockEnd)
    #expect(ended)
    #expect(rider.trainsLimiter == nil && rider.limiterFocus == nil && rider.limiterEnded == true)
    rider.limiterUntil = nil
    rider.trainsLimiter = true
    rider.limiterFocus = .vo2max
    #expect(rider.limiter(on: blockEnd.addingTimeInterval(365 * 86_400)) == .vo2max, "no block end set keeps it on")
  }
}
