import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for readiness, Health baselines and the check-ins and summaries a profile keeps.
struct ReadinessGoldenTests {
  init() { TestCatalog.load() }
  typealias M = MetricsGolden

  struct ReadingJSON: Encodable {
    let state: String, days: Int?, marker: HealthMarker?
    init(_ r: HealthBaseline.Reading) {
      switch r {
      case .noData: (state, days, marker) = ("noData", nil, nil)
      case let .learning(n): (state, days, marker) = ("learning", n, nil)
      case .notRecent: (state, days, marker) = ("notRecent", nil, nil)
      case let .ready(m): (state, days, marker) = ("ready", nil, m)
      }
    }
  }

  struct MarkerFacts: Encodable {
    let isStrain: Bool, detail: String, statusText: String
    init(_ m: HealthMarker) { (isStrain, detail, statusText) = (m.isStrain, m.detail, m.statusText) }
  }

  struct FactorJSON: Encodable {
    let title: String, detail: String, points: Int
    init(_ f: Readiness.Factor) { (title, detail, points) = (f.title, f.detail, f.points) }
  }

  struct ReadinessJSON: Encodable {
    let score: Int, level: String, factors: [FactorJSON], feeling: Feeling?, soreness: Soreness?, health: [HealthMarker]
    let source: String, headline: String, advice: String
    init(_ r: Readiness) {
      (score, level, factors, feeling, soreness, health) = (r.score, r.level.rawValue, r.factors.map(FactorJSON.init), r.feeling, r.soreness, r.health)
      (source, headline, advice) = (r.source, r.headline, r.advice)
    }
  }

  static func assessFacts(_ readings: HealthReadings, on date: Date, excluding: Set<String>, source: String?) -> AnyEncodable {
    let assessed = HealthBaseline.assess(readings, on: date, excluding: excluding, hrvSource: source)
    let markers = HealthBaseline.markers(readings, on: date, excluding: excluding, hrvSource: source)
    return AnyEncodable(goldenObject([
      "assess": Dictionary(uniqueKeysWithValues: HealthMarker.Kind.allCases.map { ($0.rawValue, ReadingJSON(assessed[$0]!)) }),
      "markers": markers, "facts": markers.map(MarkerFacts.init), "sources": HealthBaseline.hrvSources(readings),
      "preferred": HealthBaseline.preferredHRVSource(readings, picked: source),
    ]))
  }

  /// Readings like HealthReadinessTests' builder, varied by a seeded generator.
  static func readings(_ rng: inout Golden.Seeded, today: Date) -> HealthReadings {
    let cal = Calendar.golden
    let days = rng.int(0...60)
    let hrv = Double(rng.int(30...90)), resting = Double(rng.int(40...65)), sleep = Double(rng.int(20...36)) / 4
    let wobble = Double(rng.int(0...10)) / 100
    let recent = (rng.chance(0.4) ? Double(rng.int(25...110)) : hrv, rng.chance(0.4) ? Double(rng.int(38...70)) : resting,
                  rng.chance(0.5) ? Double(rng.int(16...40)) / 4 : sleep)
    let sources = rng.pick([["Watch"], ["Watch", "Ring"], [nil], ["Watch", nil]] as [[String?]])
    var result = HealthReadings()
    for back in 0..<days {
      let day = cal.date(byAdding: .day, value: -back, to: today)!
      let sign = back.isMultiple(of: 2) ? 1.0 : -1.0
      let isRecent = back < 7
      if rng.chance(0.9) {
        let hour = Double(rng.pick([2, 6, 9, 14, 16, 21]))
        result.hrv.append(HealthSample(date: day.addingTimeInterval(hour * 3600), value: ((isRecent ? recent.0 : hrv) * (1 + sign * wobble) * 4).rounded() / 4,
                                       source: rng.pick(sources)))
      }
      if rng.chance(0.2) { result.hrv.append(HealthSample(date: day.addingTimeInterval(15 * 3600), value: Double(rng.int(0...40)), source: rng.pick(sources))) }
      if rng.chance(0.9) {
        result.restingHeartRate.append(HealthSample(date: day.addingTimeInterval(8 * 3600), value: (isRecent ? recent.1 : resting) + sign))
      }
      if rng.chance(0.9) {
        let hours = back < rng.int(0...4) ? recent.2 : sleep + sign * 0.25
        let staged = rng.chance(0.3)
        result.sleep.append(SleepNight(date: day.addingTimeInterval(7 * 3600), asleep: (hours * 3600).rounded(),
                                       deep: staged ? (hours * 600).rounded() : nil, rem: staged ? (hours * 900).rounded() : nil))
      }
    }
    return result
  }

  @Test func health() throws {
    var cases: [Golden.Case] = []
    let cal = Calendar.golden
    for (name, end) in M.fixtureEnds {
      let readings = Fixtures.healthReadings(endingAt: end, calendar: .golden)
      let sick = Set((10..<16).map { ISO8601.day(cal.date(byAdding: .day, value: -$0, to: end)!, calendar: cal) })
      for (label, excluding, source) in [("plain", Set<String>(), nil as String?), ("sick", sick, nil), ("picked", Set<String>(), "Oura")] {
        cases.append(Golden.Case("fixture-\(name)-\(label)", input: goldenObject([
          "fixture": "health-\(name)", "date": end, "excluding": excluding.sorted(), "hrvSource": source,
        ]), output: Self.assessFacts(readings, on: end, excluding: excluding, source: source)))
      }
    }
    var rng = Golden.Seeded(state: 0x4EA1)
    for i in 0..<70 {
      let today = rng.pick([M.day(2026, 3, 31, hour: 9), M.day(2026, 10, 27, hour: 9), M.day(2026, 6, 10, hour: 9)])
      let readings = Self.readings(&rng, today: today)
      let excluding = Set((0..<rng.int(0...8)).map { _ in ISO8601.day(cal.date(byAdding: .day, value: -rng.int(0...40), to: today)!, calendar: cal) })
      let source: String? = rng.chance(0.3) ? rng.pick(["Watch", "Ring", "Band"]) : nil
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject([
        "readings": ReadingsJSON(readings), "date": today, "excluding": excluding.sorted(), "hrvSource": source,
      ]), output: Self.assessFacts(readings, on: today, excluding: excluding, source: source)))
    }
    try Golden.check("metrics/health", cases)
  }

  static func marker(_ rng: inout Golden.Seeded, kind: HealthMarker.Kind) -> HealthMarker {
    let (low, high): (Double, Double) = switch kind {
    case .hrv: (Double(rng.int(30...60)), Double(rng.int(61...90)))
    case .restingHeartRate: (Double(rng.int(40...50)), Double(rng.int(51...60)))
    case .sleep: (Double(rng.int(20...28)) / 4, Double(rng.int(29...36)) / 4)
    }
    let value = low + (high - low) * (rng.unit() * 1.6 - 0.3)
    return HealthMarker(kind: kind, value: value, normalLow: low, normalHigh: high,
                        status: rng.pick([.low, .normal, .high]), deep: rng.chance(0.2) ? 1.25 : nil,
                        shortNights: kind == .sleep && rng.chance(0.5) ? rng.int(1...7) : nil)
  }

  @Test func readiness() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x2EAD)
    let start = M.day(2026, 3, 1)
    for i in 0..<220 {
      let count = rng.int(10...50)
      let baseLoad = Double(rng.int(0...120))
      let activities = (0..<count).compactMap { d -> Activity? in
        rng.chance(0.25) ? nil : Activity(id: "d\(d)", source: .zephyr, name: "Ride", sport: .ride,
                                          startDate: start.addingTimeInterval(Double(d) * 86_400 + 3600), durationSec: 3600,
                                          tss: (baseLoad * (0.3 + 1.4 * rng.unit())).rounded())
      }
      let initial = Double(rng.int(0...80))
      let series = FitnessModel.series(activities: activities, from: start, through: start.addingTimeInterval(Double(count - 1) * 86_400),
                                       initialFitness: initial, initialFatigue: initial + Double(rng.int(-20...30)))
      let feeling = rng.chance(0.6) ? Feeling(rawValue: rng.int(1...5)) : nil
      let soreness = rng.chance(0.5) ? Soreness(rawValue: rng.int(1...4)) : nil
      let health = HealthMarker.Kind.allCases.filter { _ in rng.chance(0.45) }.map { Self.marker(&rng, kind: $0) }
      let points = series.map(PointJSON.init)
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject([
        "points": points, "feeling": feeling, "soreness": soreness, "health": health,
      ]), output: goldenObject([
        "readiness": Readiness.assess(series, feeling: feeling, soreness: soreness, health: health).map(ReadinessJSON.init),
        "healthFactors": Readiness.healthFactors(health, feeling: feeling, soreness: soreness).map(FactorJSON.init),
        "facts": health.map(MarkerFacts.init),
      ])))
    }
    try Golden.check("metrics/readiness", cases)
  }

  struct Step: Encodable {
    let op: String, date: Date, value: Int?, markers: [HealthMarker]?
  }

  @Test func profileDays() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0xDA75)
    let cal = Calendar.golden
    for i in 0..<60 {
      let today = rng.pick([M.day(2026, 3, 29, hour: 9), M.day(2026, 10, 25, hour: 23), M.day(2026, 12, 29, hour: 9)])
      var profile = AthleteProfile()
      var steps: [Step] = []
      var after: [AnyEncodable] = []
      for _ in 0..<rng.int(1...10) {
        let date = cal.date(byAdding: .day, value: -rng.int(0...25), to: today)!.addingTimeInterval(Double(rng.int(-6...6)) * 3600)
        switch rng.int(0...2) {
        case 0:
          let feeling = Feeling(rawValue: rng.int(1...5))!
          profile.checkIn(feeling, on: date)
          steps.append(Step(op: "checkIn", date: date, value: feeling.rawValue, markers: nil))
          after.append(AnyEncodable(goldenObject(["checkIns": profile.checkIns])))
        case 1:
          let answer = Soreness(rawValue: rng.int(1...4))!
          profile.recordSoreness(answer, on: date)
          steps.append(Step(op: "soreness", date: date, value: answer.rawValue, markers: nil))
          after.append(AnyEncodable(goldenObject(["soreness": profile.soreness])))
        default:
          let markers = rng.chance(0.2) ? [] : HealthMarker.Kind.allCases.filter { _ in rng.chance(0.6) }.map { Self.marker(&rng, kind: $0) }
          let changed = profile.recordHealth(markers, on: date)
          steps.append(Step(op: "health", date: date, value: nil, markers: markers))
          after.append(AnyEncodable(goldenObject(["health": profile.health, "changed": changed])))
        }
      }
      let synced = SyncedHealth(profile: profile, today: today)
      let weeks = synced.weeks.map { week in
        goldenObject([
          "kind": week.kind, "days": week.days.map { goldenObject(["day": $0.day, "marker": $0.marker]) },
          "latest": week.latest.map { goldenObject(["day": $0.day, "marker": $0.marker]) },
          "strainDays": week.strainDays, "syncedDays": week.syncedDays,
        ])
      }
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject(["steps": steps, "today": today]), output: goldenObject([
        "after": after, "feeling": profile.feeling(on: today), "soreness": profile.soreness(on: today),
        "markers": profile.healthMarkers(on: today),
        "synced": goldenObject(["lastSynced": synced.lastSynced, "weeks": weeks, "isCurrent": synced.isCurrent(today: today)]),
      ])))
    }
    try Golden.check("metrics/profile-days", cases)
  }
}
