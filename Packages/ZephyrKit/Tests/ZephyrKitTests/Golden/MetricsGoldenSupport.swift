import Foundation
@testable import ZephyrKit

/// Encodable mirrors of the metrics values that aren't Codable in ZephyrKit, shaped as the TypeScript engine's.
struct PointJSON: Encodable {
  let date: Date, tss: Double, fitness: Double, fatigue: Double, form: Double
  init(_ p: FitnessPoint) { (date, tss, fitness, fatigue, form) = (p.date, p.tss, p.fitness, p.fatigue, p.form) }
}

extension FitnessPoint {
  init(json p: PointJSON) { self.init(date: p.date, tss: p.tss, fitness: p.fitness, fatigue: p.fatigue, form: p.form) }
}

struct SampleJSON: Encodable {
  let date: Date, value: Double, source: String?
}

struct NightJSON: Encodable {
  let date: Date, asleep: Double, deep: Double?, rem: Double?
}

struct ReadingsJSON: Encodable {
  let hrv: [SampleJSON], restingHeartRate: [SampleJSON], sleep: [NightJSON]
  init(_ r: HealthReadings) {
    hrv = r.hrv.map { SampleJSON(date: $0.date, value: $0.value, source: $0.source) }
    restingHeartRate = r.restingHeartRate.map { SampleJSON(date: $0.date, value: $0.value, source: $0.source) }
    sleep = r.sleep.map { NightJSON(date: $0.date, asleep: $0.asleep, deep: $0.deep, rem: $0.rem) }
  }
}

struct EstimateJSON: Encodable {
  let criticalPower: Double, wPrime: Double, eFTP: Double, method: String, pointsUsed: Int
  let lastHardEffortDaysAgo: Int?, confidence: String, note: String?
  init(_ e: CriticalPowerEstimate) {
    (criticalPower, wPrime, eFTP, method, pointsUsed) = (e.criticalPower, e.wPrime, e.eFTP, e.method.rawValue, e.pointsUsed)
    (lastHardEffortDaysAgo, confidence, note) = (e.lastHardEffortDaysAgo, e.confidence.rawValue, e.confidenceNote)
  }
}

struct TestResultJSON: Encodable {
  let label: String, watts: Double?, percent: Double?, value: String?, uncertainty: Double?, note: String?, formatted: String
  init(_ r: TestResult) {
    (label, watts, percent, value, uncertainty, note, formatted) = (r.label, r.watts, r.percent, r.value, r.uncertainty, r.note, r.formatted)
  }
}

struct DatedWatts: Encodable {
  let date: Date, watts: Double
  func encode(to encoder: Encoder) throws {
    var c = encoder.unkeyedContainer()
    try c.encode(date)
    try c.encode(watts)
  }
}

enum MetricsGolden {
  /// Fixture histories ending on these days: one with spring's DST change in its last week, one with autumn's, one in summer.
  static let fixtureEnds: [(String, Date)] = [
    ("spring", day(2026, 4, 2, hour: 9)), ("autumn", day(2026, 11, 3, hour: 9)), ("summer", day(2026, 8, 12, hour: 9)),
  ]

  static func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 0) -> Date {
    Calendar.golden.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
  }

  static func activities(_ name: String) -> [Activity] {
    Fixtures.activities(endingAt: fixtureEnds.first { $0.0 == name }!.1, calendar: .golden)
  }

  /// A stream from run-length segments `[watts, seconds, wobble]`: each second is watts + wobble × (i mod 7 − 3).
  static func expand(_ segments: [[Double]]) -> [Double] {
    segments.flatMap { s in (0..<Int(s[1])).map { s[0] + s[2] * Double($0 % 7 - 3) } }
  }

  static func randomStream(_ rng: inout Golden.Seeded, count: Int, low: Int = 0, high: Int = 600) -> [Double] {
    (0..<count).map { _ in Double(rng.int(low...high)) }
  }
}
