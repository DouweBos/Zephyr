import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for the rider profile, the training summary and activity chart series.
struct ProfileGoldenTests {
  init() { TestCatalog.load() }
  typealias M = MetricsGolden

  struct ScoreJSON: Encodable {
    let dimension: String, watts: Double, wattsPerKg: Double, ratioToFTP: Double, rawScore: Double, date: Date, isHandSet: Bool, score: Int
    init(_ s: DimensionScore) {
      (dimension, watts, wattsPerKg, ratioToFTP, rawScore) = (s.dimension.rawValue, s.watts, s.wattsPerKg, s.ratioToFTP, s.rawScore)
      (date, isHandSet, score) = (s.date, s.isHandSet, s.score)
    }
  }

  struct ProfileJSON: Encodable {
    let scores: [ScoreJSON], missing: [PowerDimension], type: RiderType?, confidence: ProfileConfidence?
    let strengths: [PowerDimension], limiter: PowerDimension?, sex: Sex
    init(_ p: RiderProfile) {
      (scores, missing, type, confidence) = (p.scores.map(ScoreJSON.init), p.missing, p.type, p.confidence)
      (strengths, limiter, sex) = (p.strengths, p.limiter, p.sex)
    }
  }

  struct Best: Encodable { let watts: Double, date: Date }

  @Test func series() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x5E21)
    let recorded = M.activities("spring").first { $0.id == "fixture-recorded" }!
    func facts(_ streams: ActivityStreams?, maxPoints: Int) -> AnyEncodable {
      AnyEncodable(goldenObject([
        "kinds": ActivitySeries.kinds(in: streams).map(\.rawValue),
        "points": streams.map { s in Dictionary(uniqueKeysWithValues: ActivitySeries.Kind.allCases.map { kind in
          (kind.rawValue, ActivitySeries.points(kind, in: s, maxPoints: maxPoints).map { [Double($0.second), $0.value] })
        }) },
        "summary": streams.map { s in Dictionary(uniqueKeysWithValues: ActivitySeries.Kind.allCases.map { kind in
          (kind.rawValue, ActivitySeries.summary(kind, in: s).map { [$0.average, $0.max] })
        }) },
      ]))
    }
    cases.append(Golden.Case("recorded", input: goldenObject(["fixture": "activities-spring", "id": "fixture-recorded", "maxPoints": 300]),
                             output: facts(recorded.streams, maxPoints: 300)))
    for i in 0..<60 {
      let count = rng.int(0...80)
      var time = [Int]()
      var t = 0
      for _ in 0..<count { time.append(t); t += rng.pick([1, 1, 1, 2, 0, 5]) }
      let gps = rng.chance(0.4)
      let ragged = rng.chance(0.1)
      let streams: ActivityStreams? = rng.chance(0.05) ? nil : ActivityStreams(
        time: time, power: rng.chance(0.8) ? M.randomStream(&rng, count: ragged ? count + 1 : count) : nil,
        heartRate: rng.chance(0.6) ? M.randomStream(&rng, count: count, high: 190) : nil,
        cadence: rng.chance(0.6) ? M.randomStream(&rng, count: count, high: 110) : nil,
        latlng: gps ? (0..<count).map { _ in [52 + Double(rng.int(0...1000)) / 100_000, 5 + Double(rng.int(0...1000)) / 100_000] } : nil,
        distance: !gps && rng.chance(0.7) ? (0..<count).map { Double($0 * rng.int(0...12)) } : nil,
        altitude: rng.chance(0.5) ? M.randomStream(&rng, count: count, high: 300) : nil)
      let maxPoints = rng.pick([300, 10, 7, 1, 0, -3])
      var input = goldenObject(["maxPoints": maxPoints])
      if let streams { input["streams"] = AnyEncodable(streams) }
      cases.append(Golden.Case("seeded-\(i)", input: input, output: facts(streams, maxPoints: maxPoints)))
    }
    try Golden.check("metrics/series", cases)
  }
}
