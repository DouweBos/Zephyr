import Foundation
import Testing
@testable import ZephyrKit

struct HealthReadinessTests {
  let calendar = Calendar.training
  let today = Calendar.training.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))

  func day(_ back: Int, hour: Double = 6) -> Date {
    calendar.date(byAdding: .day, value: -back, to: today)!.addingTimeInterval(hour * 3600)
  }

  /// `days` of readings ending today, alternating ±`wobble` around each value; `recent` overrides the last 7 days.
  func readings(days: Int = 60, hrv: Double = 60, resting: Double = 50, sleep: Double = 7.5, wobble: Double = 0.04,
                recent: (hrv: Double?, resting: Double?, sleep: Double?) = (nil, nil, nil)) -> HealthReadings {
    var result = HealthReadings()
    for back in 0..<days {
      let sign = back.isMultiple(of: 2) ? 1.0 : -1.0
      let isRecent = back < 7
      result.hrv.append(HealthSample(date: day(back), value: (isRecent ? recent.hrv ?? hrv : hrv) * (1 + sign * wobble)))
      result.restingHeartRate.append(HealthSample(date: day(back), value: (isRecent ? recent.resting ?? resting : resting) + sign))
      let hours = back == 0 ? recent.sleep ?? sleep : sleep
      result.sleep.append(SleepNight(date: day(back, hour: 7), asleep: (hours + (back == 0 ? 0 : sign * 0.25)) * 3600))
    }
    return result
  }

  func rested() -> [FitnessPoint] {
    let start = calendar.date(byAdding: .day, value: -43, to: today)!
    let activities = (0..<40).map { n in
      Activity(id: "d\(n)", source: .zephyr, name: "Ride", sport: .ride,
               startDate: start.addingTimeInterval(Double(n) * 86_400 + 3600), durationSec: 3600, tss: 50)
    }
    return FitnessModel.series(activities: activities, from: start, through: today, initialFitness: 50, initialFatigue: 50)
  }

  @Test func aLowHRVWeekLowersReadiness() throws {
    let markers = HealthBaseline.markers(Fixtures.healthReadings(endingAt: today), on: today)
    let hrv = try #require(markers.first { $0.kind == .hrv })
    #expect(hrv.status == .low && hrv.value < hrv.normalLow)
    let without = try #require(Readiness.assess(rested()))
    let with = try #require(Readiness.assess(rested(), health: markers))
    #expect(with.score == without.score + Readiness.lowHRV)
    #expect(with.factors.contains { $0.title == "HRV" && $0.points == Readiness.lowHRV && $0.detail.contains("normal") })
    #expect(with.source == "From your training load and Health")
  }

  @Test func markersInTheirNormalRangeShowButAddNothing() throws {
    let markers = HealthBaseline.markers(readings(), on: today)
    #expect(Set(markers.map(\.kind)) == Set(HealthMarker.Kind.allCases))
    #expect(markers.allSatisfy { $0.status == .normal })
    let without = try #require(Readiness.assess(rested(), feeling: .good))
    let with = try #require(Readiness.assess(rested(), feeling: .good, health: markers))
    #expect(with.score == without.score)
    #expect(with.factors.filter { $0.points == 0 }.map(\.title).sorted() == ["HRV", "Resting HR", "Sleep"])
    #expect(with.source == "From your training load, how you feel and Health")
  }

  @Test func onlyTheStrainSideOfNormalCounts() throws {
    let strained = HealthBaseline.markers(readings(recent: (40, 56, 5.5)), on: today)
    #expect(strained.map(\.status) == [.low, .high, .low])
    let base = try #require(Readiness.assess(rested()))
    let all = try #require(Readiness.assess(rested(), health: strained))
    #expect(all.score == base.score + Readiness.lowHRV + Readiness.raisedRestingHR + Readiness.shortSleep)
    // Objective markers together never outweigh feeling awful.
    #expect(-(Readiness.lowHRV + Readiness.raisedRestingHR + Readiness.shortSleep) < -Feeling.awful.points)

    let fresh = HealthBaseline.markers(readings(recent: (80, 44, 9.5)), on: today)
    #expect(fresh.map(\.status) == [.high, .low, .high])
    #expect(try #require(Readiness.assess(rested(), health: fresh)).score == base.score)
  }

  @Test func aMarkerWaitsForTwoWeeksOfBaselineAndRecentReadings() throws {
    let short = HealthBaseline.assess(readings(days: 12), on: today)
    #expect(short[.hrv] == .learning(days: 12) && short[.sleep] == .learning(days: 12))
    #expect(HealthBaseline.markers(readings(days: 12), on: today).isEmpty)

    var stale = readings()
    stale.hrv.removeAll { calendar.days(from: $0.date, to: today) < 5 }
    stale.sleep.removeAll { calendar.days(from: $0.date, to: today) == 0 }
    let assessed = HealthBaseline.assess(stale, on: today)
    #expect(assessed[.hrv] == .notRecent && assessed[.sleep] == .notRecent)
    #expect(assessed[.restingHeartRate]?.marker != nil)
  }

  @Test func withoutHealthDataReadinessIsTheCheckInAlone() throws {
    let assessed = HealthBaseline.assess(.empty, on: today)
    #expect(HealthMarker.Kind.allCases.allSatisfy { assessed[$0] == .noData })
    let alone = try #require(Readiness.assess(rested(), feeling: .tired))
    let empty = try #require(Readiness.assess(rested(), feeling: .tired, health: HealthBaseline.markers(.empty, on: today)))
    #expect(alone == empty && alone.source == "From your training load and how you feel")
  }

  @Test func hrvPrefersTheNightAndMorningOverDaytimeReadings() throws {
    var data = readings()
    for back in 0..<7 { data.hrv.append(HealthSample(date: day(back, hour: 16), value: 20)) }
    #expect(HealthBaseline.markers(data, on: today).first { $0.kind == .hrv }?.status == .normal)
  }

  @Test func sixHoursOrLessIsShortWhateverTheRidersNormal() throws {
    let night = { (hours: Double) in
      HealthBaseline.markers(self.readings(sleep: 6.2, recent: (nil, nil, hours)), on: self.today).first { $0.kind == .sleep }
    }
    #expect(night(6.2)?.status == .normal)
    #expect(night(6.0)?.status == .low && night(6.0)?.isStrain == true)
  }

  @Test func sleepStagesCarryThroughWhenRecorded() throws {
    var data = readings()
    data.sleep.removeAll { calendar.days(from: $0.date, to: today) == 0 }
    data.sleep.append(SleepNight(date: day(0, hour: 7), asleep: 7.5 * 3600, deep: 3600, rem: 1.5 * 3600))
    let sleep = try #require(HealthBaseline.markers(data, on: today).first { $0.kind == .sleep })
    #expect(sleep.deep == 1 && sleep.rem == 1.5)
    #expect(HealthBaseline.markers(readings(), on: today).first { $0.kind == .sleep }?.deep == nil)
  }

  @Test func healthSyncsInTheProfileAsADailySummaryAndExpires() throws {
    var profile = AthleteProfile()
    let markers = HealthBaseline.markers(Fixtures.healthReadings(endingAt: today), on: today)
    let first = profile.recordHealth(markers, on: day(20))
    let second = profile.recordHealth(markers, on: today)
    let again = profile.recordHealth(markers, on: today)
    #expect(first && second && !again)
    #expect(profile.health?.keys.count == 1 && profile.healthMarkers(on: today) == markers)
    let synced = try JSONDecoder().decode(AthleteProfile.self, from: JSONEncoder().encode(profile))
    #expect(synced.healthMarkers(on: today) == markers)
    let cleared = profile.recordHealth([], on: today)
    #expect(cleared && profile.health == nil)
  }
}
