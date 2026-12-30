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

  @Test func riderProfile() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9F0)
    let now = M.day(2026, 4, 15, hour: 12)
    for i in 0..<220 {
      let kg = Double(rng.int(45...100))
      // Scores on Coggan's table, close together a third of the time so all-rounders come up.
      let center = Double(rng.int(0...100)), spread = rng.chance(0.33) ? 8.0 : 70.0
      let table = RiderProfile.reference
      let perKg = Dictionary(uniqueKeysWithValues: PowerDimension.allCases.map { d in
        let range = table[d]!
        return (d, range.lowerBound + (range.upperBound - range.lowerBound) * (center + spread * (rng.unit() - 0.5)) / 100)
      })
      var bests: [PowerDimension: (watts: Double, date: Date)] = [:]
      for d in PowerDimension.allCases where rng.chance(0.96) {
        bests[d] = (((perKg[d]! * kg) * 4).rounded() / 4, now.addingTimeInterval(-Double(rng.int(0...80)) * 86_400))
      }
      let ftp: Double? = rng.chance(0.4) ? Double(rng.int(150...400)) : nil
      let sex: Sex? = rng.chance(0.3) ? rng.pick([.female, .male]) : nil
      let handSet: (watts: Double, date: Date)? = rng.chance(0.25)
        ? (Double(rng.int(-10...400)), now.addingTimeInterval(-Double(rng.int(-5...90)) * 86_400)) : nil
      let profile = RiderProfile.assess(bests: bests, weightKg: kg, ftp: ftp, sex: sex, handSetFTP: handSet, now: now)
      cases.append(Golden.Case("bests-\(i)", input: goldenObject([
        "bests": Dictionary(uniqueKeysWithValues: bests.map { ($0.key.rawValue, Best(watts: $0.value.watts, date: $0.value.date)) }),
        "weightKg": kg, "ftp": ftp, "sex": sex, "handSetFTP": handSet.map { Best(watts: $0.watts, date: $0.date) }, "now": now,
      ]), output: ProfileJSON(profile)))
    }
    for (name, end) in M.fixtureEnds {
      let profile = RiderProfile.assess(activities: M.activities(name), weightKg: 71, ftp: 255, now: end)
      cases.append(Golden.Case("fixture-\(name)", input: goldenObject(["fixture": "activities-\(name)", "weightKg": 71.0, "ftp": 255.0, "now": end]),
                               output: ProfileJSON(profile)))
    }
    for i in 0..<40 {
      let activities = (0..<rng.int(0...6)).map { n in
        Activity(id: "r\(n)", source: .zephyr, name: "Ride", sport: .ride, startDate: now.addingTimeInterval(-Double(rng.int(-3...120)) * 86_400),
                 durationSec: 3600, meanMax: rng.chance(0.1) ? nil : Dictionary(uniqueKeysWithValues: [5, 60, 300, 1200].filter { _ in rng.chance(0.8) }
                   .map { ($0, Double(rng.int(0...1400 / ($0 < 60 ? 1 : $0 < 300 ? 2 : 4)))) }))
      }
      let kg = Double(rng.int(20...95))
      let profile = RiderProfile.assess(activities: activities, weightKg: kg, ftp: nil, now: now)
      cases.append(Golden.Case("activities-\(i)", input: goldenObject(["activities": activities, "weightKg": kg, "now": now]),
                               output: ProfileJSON(profile)))
    }
    let sustained = (0..<40).map { _ in (Double(rng.int(150...420)), Double(rng.int(40...100)), rng.pick([Sex.female, .male])) }
    cases.append(Golden.Case("sustained", input: goldenObject(["riders": sustained.map { goldenObject(["ftp": $0.0, "kg": $0.1, "sex": $0.2]) }]),
                             output: sustained.map { RiderProfile.sustainedType(ftpWatts: $0.0, weightKg: $0.1, sex: $0.2) }))
    try Golden.check("metrics/rider-profile", cases)
  }

  @Test func summary() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x5A11)
    let start = M.day(2026, 3, 20, hour: 7)
    let steps = WorkoutLibrary.template(id: "ss-3x12")!.steps
    for i in 0..<120 {
      let activities = (0..<rng.int(0...8)).map { n -> Activity in
        let duration = rng.int(60...7200)
        var a = Activity(id: "a\(n)", source: .strava, name: "Ride", sport: rng.pick([.ride, .virtualRide, .strength, .other, .ride]),
                         startDate: start.addingTimeInterval(Double(rng.int(-200...900)) * 3600), durationSec: duration,
                         movingSec: rng.chance(0.4) ? rng.int(0...duration) : nil,
                         distanceM: rng.chance(0.7) ? Double(rng.int(0...90_000)) : nil, elevationM: rng.chance(0.5) ? Double(rng.int(0...2000)) : nil,
                         avgPower: rng.chance(0.3) ? Double(rng.int(-5...300)) : nil, normalizedPower: rng.chance(0.3) ? Double(rng.int(-5...320)) : nil,
                         avgHeartRate: rng.chance(0.4) ? Double(rng.int(-5...190)) : nil, tss: rng.chance(0.8) ? Double(rng.int(0...300)) / 2 : nil)
        if rng.chance(0.35) {
          a.streams = ActivityStreams(time: [], power: rng.chance(0.7) ? M.randomStream(&rng, count: rng.int(0...60), high: 700) : nil,
                                      heartRate: rng.chance(0.6) ? M.randomStream(&rng, count: rng.int(0...60), high: 200) : nil)
        }
        if rng.chance(0.4) {
          a.meanMax = Dictionary(uniqueKeysWithValues: TrainingSummary.recordDurations.filter { _ in rng.chance(0.6) }.map { ($0, Double(rng.int(100...1200))) })
        }
        return a
      }
      let planned = Set(activities.filter { _ in rng.chance(0.3) }.map(\.id))
      let ftp = Double(rng.int(-10...330)), threshold = Double(rng.int(-10...185))
      let from = start.addingTimeInterval(Double(rng.int(-100...400)) * 3600)
      let to = from.addingTimeInterval(Double(rng.int(-24...600)) * 3600)
      let since = start.addingTimeInterval(Double(rng.int(-100...900)) * 3600)
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject([
        "activities": activities, "planned": planned.sorted(), "ftp": ftp, "threshold": threshold, "from": from, "to": to, "since": since,
      ]), output: goldenObject([
        "totals": goldenObject(["activities": TrainingSummary.totals(activities, from: from, to: to).activities,
                                "seconds": TrainingSummary.totals(activities, from: from, to: to).seconds,
                                "distanceM": TrainingSummary.totals(activities, from: from, to: to).distanceM,
                                "elevationM": TrainingSummary.totals(activities, from: from, to: to).elevationM,
                                "tss": TrainingSummary.totals(activities, from: from, to: to).tss]),
        "zones": TrainingSummary.timeInZones(activities, ftp: ftp) { planned.contains($0.id) ? steps : nil },
        "heartZones": TrainingSummary.timeInHeartRateZones(activities, thresholdHR: threshold),
        "records": TrainingSummary.records(activities, since: since).map { [Double($0.seconds), $0.watts, $0.previous] },
        "hasHeartRate": activities.map(\.hasHeartRate),
      ])))
    }
    for i in 0..<40 {
      let daily = (0..<rng.int(1...60)).map { _ in Double(rng.int(0...160)) }
      let initial = Double(rng.int(0...100))
      let points = FitnessModel.series(activities: daily.enumerated().map { day, tss in
        Activity(id: "d\(day)", source: .zephyr, name: "R", sport: .ride, startDate: start.addingTimeInterval(Double(day) * 86_400), durationSec: 3600, tss: tss)
      }, from: start, through: start.addingTimeInterval(Double(daily.count - 1) * 86_400), initialFitness: initial, initialFatigue: initial)
      let days = rng.int(1...40)
      let trend = TrainingSummary.trend(points, days: days)
      let weeks = (0..<rng.int(0...8)).map { _ in [Double(rng.int(0...500)), Double(rng.int(0...500))] }
      cases.append(Golden.Case("trend-\(i)", input: goldenObject(["points": points.map(PointJSON.init), "days": days, "weeks": weeks]),
                               output: goldenObject([
                                 "trend": trend.map { goldenObject(["direction": $0.direction.rawValue, "change": $0.change, "headline": $0.headline]) },
                                 "streak": TrainingSummary.streak(weeks.map { (planned: $0[0], done: $0[1]) }),
                               ])))
    }
    try Golden.check("metrics/summary", cases)
  }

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
