import Foundation
import Testing
@testable import ZephyrKit

/// Above-normal HRV, HRV per source, short sleep in a row and soreness.
struct ReadinessSignalsTests {
  let base = HealthReadinessTests()
  var today: Date { base.today }

  @Test func aboveNormalHRVCountsOnlyWithRaisedRestingHROrAPoorCheckIn() throws {
    let high = HealthBaseline.markers(base.readings(recent: (80, nil, nil)), on: today)
    #expect(high.first { $0.kind == .hrv }?.status == .high)
    let alone = try #require(Readiness.assess(base.rested(), feeling: .good, health: high))
    #expect(alone.factors.first { $0.title == "HRV" }?.points == 0)

    let raised = HealthBaseline.markers(base.readings(recent: (80, 56, nil)), on: today)
    let withHR = try #require(Readiness.assess(base.rested(), health: raised))
    #expect(withHR.factors.first { $0.title == "HRV" }?.points == Readiness.lowHRV)

    let tired = try #require(Readiness.assess(base.rested(), feeling: .tired, health: high))
    #expect(tired.factors.first { $0.title == "HRV" }?.points == Readiness.lowHRV)
    let sore = try #require(Readiness.assess(base.rested(), soreness: .sore, health: high))
    #expect(sore.factors.first { $0.title == "HRV" }?.points == Readiness.lowHRV)
  }

  @Test func theHRVBaselineUsesThePreferredSourceOnly() throws {
    // A watch reading 60 for months, then a ring that reads 45 for the same rider this week.
    var data = HealthReadings()
    for back in 0..<60 {
      data.hrv.append(HealthSample(date: base.day(back), value: back.isMultiple(of: 2) ? 62 : 58, source: "Watch"))
    }
    for back in 0..<5 { data.hrv.append(HealthSample(date: base.day(back, hour: 3), value: 45, source: "Ring")) }
    data.hrv.append(HealthSample(date: base.day(0, hour: 8), value: 44, source: "Ring"))

    #expect(HealthBaseline.hrvSources(data) == ["Ring", "Watch"])
    #expect(HealthBaseline.preferredHRVSource(data, picked: nil) == "Ring")
    // The ring alone has no baseline yet, so its lower values aren't read as a dip.
    #expect(HealthBaseline.assess(data, on: today)[.hrv] == .learning(days: 5))

    let watch = try #require(HealthBaseline.markers(data, on: today, hrvSource: "Watch").first { $0.kind == .hrv })
    #expect(watch.status == .normal && watch.source == "Watch")
    // A pick with no readings falls back to the latest source.
    #expect(HealthBaseline.preferredHRVSource(data, picked: "Band") == "Ring")
  }

  @Test func sleepUnderSevenHoursCountsAndShortNightsInARowWeighMore() throws {
    let sleep = { (data: HealthReadings) in HealthBaseline.markers(data, on: self.today).first { $0.kind == .sleep }! }
    // A steady seven-hour sleeper: 6h 48m is inside their normal but short for an athlete.
    let nights = { (last: Double) in
      HealthReadings(sleep: (0..<40).map { SleepNight(date: self.base.day($0, hour: 7), asleep: ($0 == 0 ? last : 7) * 3600) })
    }
    let one = sleep(nights(6.8))
    #expect(one.status == .normal && one.isStrain && one.shortNights == 1)
    #expect(Readiness.factor(one).points == Readiness.shortishSleep)
    #expect(Readiness.factor(sleep(nights(7.1))).points == 0)
    // A habitual 6.6-hour sleeper builds a debt night after night, capped.
    let habitual = sleep(base.readings(sleep: 6.6, recent: (nil, nil, 6.5)))
    #expect(habitual.status == .normal && (habitual.shortNights ?? 0) > 4)
    #expect(Readiness.factor(habitual).points == Readiness.shortishSleep + Readiness.shortNightsExtraCap)

    var run = base.readings(sleep: 7.6)
    run.sleep.removeAll { base.calendar.days(from: $0.date, to: today) < 3 }
    for back in 0..<3 { run.sleep.append(SleepNight(date: base.day(back, hour: 7), asleep: 6.5 * 3600)) }
    let three = sleep(run)
    #expect(three.shortNights == 3 && three.detail.hasSuffix("3 short nights"))
    // Below this rider's normal, so short, plus two more short nights before it.
    #expect(Readiness.factor(three).points == Readiness.shortSleep + 2 * Readiness.shortNightInARow)
  }

  @Test func healthTogetherNeverOutweighsFeelingAwful() throws {
    var run = base.readings(recent: (40, 56, nil))
    run.sleep.removeAll { base.calendar.days(from: $0.date, to: today) < 6 }
    for back in 0..<6 { run.sleep.append(SleepNight(date: base.day(back, hour: 7), asleep: 5 * 3600)) }
    let markers = HealthBaseline.markers(run, on: today)
    let total = Readiness.healthFactors(markers, feeling: nil, soreness: nil).map(\.points).reduce(0, +)
    #expect(total == Readiness.healthCap && -total < -Feeling.awful.points)
  }

  @Test func sorenessCountsBesideTheCheckInAndSyncs() throws {
    let without = try #require(Readiness.assess(base.rested(), feeling: .okay))
    let sore = try #require(Readiness.assess(base.rested(), feeling: .okay, soreness: .verySore))
    #expect(sore.score == without.score + Soreness.verySore.points)
    #expect(sore.factors.contains { $0.title == "Soreness" && $0.detail == "Very sore" })
    #expect(Soreness.allCases.map(\.points) == Soreness.allCases.map(\.points).sorted(by: >))
    #expect(-Soreness.verySore.points < -Feeling.awful.points)
    let alone = try #require(Readiness.assess(base.rested(), soreness: .light))
    #expect(alone.source == "From your training load and how you feel")

    var profile = AthleteProfile()
    profile.recordSoreness(.sore, on: base.day(20))
    profile.recordSoreness(.light, on: today)
    #expect(profile.soreness?.count == 1)
    let synced = try JSONDecoder().decode(AthleteProfile.self, from: JSONEncoder().encode(profile))
    #expect(synced.soreness(on: today) == .light)
  }
}
