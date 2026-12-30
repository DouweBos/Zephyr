import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for the check-ins and Health summaries a profile keeps; the Health baselines' are frozen, their Swift gone.
struct ReadinessGoldenTests {
  init() { TestCatalog.load() }
  typealias M = MetricsGolden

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
