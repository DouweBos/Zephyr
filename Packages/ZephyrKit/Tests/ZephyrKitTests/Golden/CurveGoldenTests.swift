import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for the power curve, critical power and eFTP, and fitness test results.
struct CurveGoldenTests {
  init() { TestCatalog.load() }
  typealias M = MetricsGolden

  @Test func powerCurve() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0xC0E1)
    for i in 0..<60 {
      let power = M.randomStream(&rng, count: rng.int(0...130))
      let custom = rng.chance(0.3) ? (0..<rng.int(0...5)).map { _ in rng.int(1...140) } : nil
      let curve = custom.map { PowerCurve.meanMax(power, durations: $0) } ?? PowerCurve.meanMax(power)
      var input = goldenObject(["power": power])
      if let custom { input["durations"] = AnyEncodable(custom) }
      cases.append(Golden.Case("meanMax-\(i)", input: input, output: curve))
    }
    cases.append(Golden.Case("meanMax-best-window", input: goldenObject(["segments": [[150.0, 300, 0], [320, 300, 0], [150, 600, 0]]]),
                             output: PowerCurve.meanMax(M.expand([[150, 300, 0], [320, 300, 0], [150, 600, 0]]))))
    let start = M.day(2026, 5, 1, hour: 8)
    for i in 0..<40 {
      let activities = (0..<rng.int(0...6)).map { n in
        Activity(id: "a\(n)", source: .zephyr, name: "R", sport: .ride, startDate: start.addingTimeInterval(Double(rng.int(0...60)) * 86_400),
                 durationSec: 3600, meanMax: rng.chance(0.2) ? nil : Dictionary(uniqueKeysWithValues:
                   PowerCurve.durations.filter { _ in rng.chance(0.5) }.map { ($0, Double(rng.int(100...900))) }))
      }
      let since = start.addingTimeInterval(Double(rng.int(0...60)) * 86_400)
      cases.append(Golden.Case("since-\(i)", input: goldenObject(["activities": activities, "since": since]),
                               output: goldenObject(["since": PowerCurve.curve(for: activities, since: since),
                                                     "merged": PowerCurve.merge(activities.compactMap(\.meanMax))])))
    }
    let seconds = [0, 1, 5, 59, 60, 61, 90, 300, 3599, 3600, 3660, 5400, 7199, 7200, 10_000]
    cases.append(Golden.Case("labels", input: goldenObject(["seconds": seconds]), output: seconds.map(PowerCurve.label(for:))))
    try Golden.check("metrics/curve", cases)
  }

  static func modelCurve(_ rng: inout Golden.Seeded) -> [Int: Double] {
    let cp = Double(rng.int(150...380)), wPrime = Double(rng.int(5...40)) * 1000
    let durations = PowerCurve.durations.filter { _ in rng.chance(0.45) }
    let noise = rng.chance(0.5) ? 0 : Double(rng.int(0...40)) / 1000
    return Dictionary(uniqueKeysWithValues: durations.map { d in
      let wobble = 1 + noise * (rng.unit() - 0.5)
      return (d, rng.chance(0.05) ? 0 : ((cp + wPrime / Double(d)) * wobble * 4).rounded() / 4)
    })
  }

  @Test func criticalPower() throws {
    var cases: [Golden.Case] = []
    let model = { (cp: Double, w: Double, ds: [Int]) in Dictionary(uniqueKeysWithValues: ds.map { ($0, cp + w / Double($0)) }) }
    let named: [(String, [Int: Double])] = [
      ("recovers", model(280, 20_000, [180, 300, 600, 900, 1200])),
      ("twenty-only", [1200: 300]), ("empty", [:]),
      ("no-twelve", model(280, 18_000, [180, 240, 300, 420, 600])),
      ("with-twelve", model(280, 18_000, [180, 300, 720])),
      ("absurd", [180: 300, 300: 299, 1200: 298]), ("flat-variance", [720: 300]),
      ("negative-cp", [180: 100, 720: 10, 1200: 5]),
    ]
    for (name, curve) in named {
      cases.append(Golden.Case(name, input: goldenObject(["curve": curve]), output: EstimateJSON(CriticalPower.estimate(curve: curve))))
    }
    var rng = Golden.Seeded(state: 0xC9)
    for i in 0..<150 {
      let curve = Self.modelCurve(&rng)
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject(["curve": curve]), output: EstimateJSON(CriticalPower.estimate(curve: curve))))
    }
    try Golden.check("metrics/critical-power", cases)
  }

  @Test func eftp() throws {
    var cases: [Golden.Case] = []
    for (name, end) in M.fixtureEnds {
      let activities = M.activities(name)
      cases.append(Golden.Case("fixture-\(name)", input: goldenObject(["fixture": "activities-\(name)", "now": end, "weeks": 16]),
                               output: goldenObject([
                                 "estimate": EstimateJSON(CriticalPower.estimate(activities: activities, now: end)),
                                 "history": CriticalPower.history(activities: activities, weeks: 16, endingAt: end).map(DatedWatts.init),
                               ])))
    }
    var rng = Golden.Seeded(state: 0xEF7)
    let now = M.day(2026, 4, 1, hour: 10)
    for i in 0..<70 {
      let activities = (0..<rng.int(0...8)).map { n -> Activity in
        var curve = Self.modelCurve(&rng)
        if rng.chance(0.4) { curve = curve.mapValues { $0 * 0.75 } }
        return Activity(id: "r\(n)", source: .zephyr, name: "Ride", sport: .ride,
                        startDate: now.addingTimeInterval(-Double(rng.int(-5 * 24...140 * 24)) * 3600), durationSec: 3600,
                        meanMax: rng.chance(0.1) ? nil : curve)
      }
      let weeks = rng.int(0...20)
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject(["activities": activities, "now": now, "weeks": weeks]),
                               output: goldenObject([
                                 "estimate": EstimateJSON(CriticalPower.estimate(activities: activities, now: now)),
                                 "history": CriticalPower.history(activities: activities, weeks: weeks, endingAt: now).map(DatedWatts.init),
                               ])))
    }
    try Golden.check("metrics/eftp", cases)
  }

  struct TestFacts: Encodable {
    let ftp: Double?, thresholdHeartRate: Int?, results: [TestResultJSON], resultsWithWeight: [TestResultJSON]
  }

  @Test func fitnessTests() throws {
    var cases: [Golden.Case] = []
    func add(_ name: String, _ test: FitnessTest, _ power: [[Double]], heart: [[Double]] = [], weight: Double = 70) {
      let p = M.expand(power), h = M.expand(heart)
      let facts = TestFacts(
        ftp: test.ftp(from: p), thresholdHeartRate: test.thresholdHeartRate(power: p, heartRate: h),
        results: test.results(from: p, heartRate: h).map(TestResultJSON.init),
        resultsWithWeight: test.results(from: p, weightKg: weight, heartRate: h).map(TestResultJSON.init))
      cases.append(Golden.Case(name, input: goldenObject(["test": test, "power": power, "heart": heart, "weightKg": weight]),
                               output: facts))
    }
    add("ftp20", .ftp20, [[150, 600, 0], [300, 1200, 0], [100, 300, 0]])
    add("ftp20-threshold", .ftp20, [[150, 900, 0], [300, 1200, 0], [100, 600, 0]],
        heart: [[120, 900, 0], [170, 1200, 3], [130, 600, 0]])
    add("ftp20-no-heart", .ftp20, [[150, 900, 0], [300, 1200, 0]], heart: [[0, 2100, 0]])
    add("ramp", .ramp, (0..<10).map { [Double(150 + $0 * 20), 60, 0] })
    add("durability", .aerobicDurability, [[320, 720, 0], [180, 3600, 0], [288, 720, 0]])
    add("durability-flat", .aerobicDurability, [[300, 720, 0], [180, 3600, 0], [296, 720, 0]])
    add("cp", .criticalPower, [[360, 180, 0], [100, 1200, 0], [300, 720, 0]])
    add("warmup", .warmup, [[150, 600, 0]])
    add("anaerobic", .anaerobic, [[200, 300, 2], [900, 20, 5], [500, 60, 4], [350, 300, 1]])
    add("anaerobic-durability", .anaerobicDurability, [[700, 20, 0], [200, 600, 3], [650, 20, 0]])
    var rng = Golden.Seeded(state: 0x7E57)
    for i in 0..<100 {
      let test = rng.pick(FitnessTest.allCases)
      let power = (0..<rng.int(1...5)).map { _ in [Double(rng.int(0...700)), Double(rng.int(1...1500)), Double(rng.int(0...10))] }
      let heart = rng.chance(0.4) ? (0..<rng.int(1...3)).map { _ in [Double(rng.int(0...190)), Double(rng.int(1...2000)), Double(rng.int(0...4))] } : []
      add("seeded-\(i)", test, power, heart: heart, weight: Double(rng.int(-1...100)))
    }
    for i in 0..<40 {
      let curve = Dictionary(uniqueKeysWithValues: [60, 180, 720, 1200].filter { _ in rng.chance(0.7) }.map { ($0, Double(rng.int(-50...600))) })
      cases.append(Golden.Case("curve-\(i)", input: goldenObject(["curve": curve]),
                               output: FitnessTest.allCases.map { test in test.ftp(curve: curve) }))
    }
    let pairs = [(250.0, 245.0), (260, 245), (100, 0), (0, 100), (103, 100), (97, 100), (102.9, 100)]
    cases.append(Golden.Case("real-change", input: goldenObject(["pairs": pairs.map { [$0.0, $0.1] }]),
                             output: pairs.map { FitnessTest.isRealChange($0.0, from: $0.1) }))
    try Golden.check("metrics/fitness-tests", cases)
  }
}
