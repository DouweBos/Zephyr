import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for training load, fitness and its forecast: NP, TSS, hrTSS, scoring an activity, the fitness series.
struct LoadGoldenTests {
  init() { TestCatalog.load() }
  typealias M = MetricsGolden

  /// The fixture rider's histories and Health readings, which other metrics goldens refer to by name.
  @Test func fixtures() throws {
    var cases: [Golden.Case] = []
    for (name, end) in M.fixtureEnds {
      cases.append(Golden.Case("activities-\(name)", input: goldenObject(["endingAt": end]), output: M.activities(name)))
      cases.append(Golden.Case("health-\(name)", input: goldenObject(["endingAt": end]),
                               output: ReadingsJSON(Fixtures.healthReadings(endingAt: end, calendar: .golden))))
    }
    try Golden.check("metrics/fixtures", cases)
  }

  struct StreamFacts: Encodable {
    let np: Double?, tss: Double, hrTSS: Double, hrTSSAverage: Double
  }

  @Test func load() throws {
    var cases: [Golden.Case] = []
    func add(_ name: String, power: [Double], segments: [[Double]]? = nil, heart: [Double], ftp: Double, threshold: Double,
             averageHR: Double, durationSec: Int) {
      let stream = segments.map(M.expand) ?? power
      let np = TrainingLoad.normalizedPower(stream)
      let facts = StreamFacts(
        np: np, tss: TrainingLoad.tss(durationSec: durationSec, normalizedPower: np ?? 0, ftp: ftp),
        hrTSS: TrainingLoad.heartRateTSS(heartRate: heart, thresholdHR: threshold),
        hrTSSAverage: TrainingLoad.heartRateTSS(durationSec: durationSec, averageHR: averageHR, thresholdHR: threshold))
      let input = segments.map { goldenObject(["segments": $0, "heart": heart, "ftp": ftp, "threshold": threshold,
                                               "averageHR": averageHR, "durationSec": durationSec]) }
        ?? goldenObject(["power": power, "heart": heart, "ftp": ftp, "threshold": threshold, "averageHR": averageHR,
                         "durationSec": durationSec])
      cases.append(Golden.Case(name, input: input, output: facts))
    }
    add("steady-hour", power: [], segments: [[250, 3600, 0]], heart: [], ftp: 250, threshold: 170, averageHR: 150, durationSec: 3600)
    add("on-off", power: [], segments: Array(repeating: [[400, 30, 0], [100, 30, 0]], count: 30).flatMap { $0 }, heart: [150, 0, 200],
        ftp: 250, threshold: 170, averageHR: 190, durationSec: 1800)
    add("empty", power: [], heart: [], ftp: 0, threshold: 0, averageHR: 0, durationSec: 0)
    add("short", power: [100, 200, 300], heart: [120], ftp: -5, threshold: 160, averageHR: 0, durationSec: 3)
    add("exactly-30", power: (0..<30).map { Double($0 * 10) }, heart: [], ftp: 200, threshold: 150, averageHR: 140, durationSec: 30)
    var rng = Golden.Seeded(state: 0x10AD)
    for i in 0..<120 {
      let segments: [[Double]]? = rng.chance(0.3) ? (0..<rng.int(1...4)).map { _ in
        [Double(rng.int(0...500)), Double(rng.int(1...900)), Double(rng.int(0...20))]
      } : nil
      let power = segments == nil ? M.randomStream(&rng, count: rng.int(0...150)) : []
      add("seeded-\(i)", power: power, segments: segments, heart: M.randomStream(&rng, count: rng.int(0...40), high: 200),
          ftp: Double(rng.int(0...350)), threshold: Double(rng.int(0...190)), averageHR: Double(rng.int(0...200)),
          durationSec: rng.int(0...10_000))
    }
    try Golden.check("metrics/load", cases)
  }

  struct ScoreFacts: Encodable {
    let tss: Double?, method: String, normalizedPower: Double?, avgPower: Double?, meanMax: [Int: Double]?
  }

  @Test func scoring() throws {
    var cases: [Golden.Case] = []
    let fixture = M.activities("spring")
    for (index, activity) in fixture.enumerated() {
      let (scored, method) = TrainingLoad.score(activity, ftp: 255, profile: Fixtures.athlete)
      cases.append(Golden.Case("fixture-\(index)", input: goldenObject(["fixture": "activities-spring", "index": index, "ftp": 255.0,
                                                                         "profile": Fixtures.athlete]),
                               output: ScoreFacts(tss: scored.tss, method: method.rawValue, normalizedPower: scored.normalizedPower,
                                                  avgPower: scored.avgPower, meanMax: scored.meanMax)))
    }
    var rng = Golden.Seeded(state: 0x5C0E)
    let start = M.day(2026, 3, 1, hour: 7)
    let templates = WorkoutLibrary.catalog.strengthSessions.map(\.id) + ["none"]
    for i in 0..<150 {
      let sport = rng.pick([Sport.ride, .virtualRide, .strength, .other])
      let duration = rng.int(0...14_400)
      var activity = Activity(id: "a\(i)", source: .zephyr, name: "A", sport: sport,
                              startDate: start.addingTimeInterval(Double(rng.int(0...200)) * 3600), durationSec: duration,
                              movingSec: rng.chance(0.3) ? rng.int(0...duration) : nil)
      if rng.chance(0.3) {
        activity.streams = ActivityStreams(time: [], power: M.randomStream(&rng, count: rng.int(0...90)),
                                           heartRate: rng.chance(0.5) ? M.randomStream(&rng, count: rng.int(0...30), high: 200) : nil)
      } else if rng.chance(0.3) {
        activity.streams = ActivityStreams(time: [], heartRate: M.randomStream(&rng, count: rng.int(0...30), high: 200))
      }
      if rng.chance(0.2) { activity.normalizedPower = Double(rng.int(-10...350)) }
      if rng.chance(0.2) { activity.avgPower = Double(rng.int(-10...300)) }
      if rng.chance(0.3) { activity.avgHeartRate = Double(rng.int(-5...190)) }
      if rng.chance(0.15) { activity.meanMax = [60: Double(rng.int(100...500))] }
      if rng.chance(0.2) {
        let exercises = (0..<rng.int(0...4)).map { e in
          ExerciseLog(exerciseID: "ex\(e)", sets: (0..<rng.int(0...4)).map { _ in
            SetLog(reps: rng.int(1...12), weightKg: Double(rng.int(0...80)), rpe: rng.chance(0.5) ? Double(rng.int(1...10)) : nil,
                   completed: rng.chance(0.8))
          })
        }
        activity.strength = StrengthLog(templateID: rng.pick(templates), performedAt: activity.startDate,
                                        durationMinutes: rng.int(0...90), exercises: exercises,
                                        sessionRPE: rng.chance(0.4) ? Double(rng.int(1...10)) : nil)
      }
      var profile = AthleteProfile(maxHeartRate: rng.int(150...205))
      if rng.chance(0.3) { profile.thresholdHeartRateOverride = rng.int(140...185) }
      if rng.chance(0.3) {
        profile.rpeCalibration = RPECalibration(scale: 0.5 + rng.unit(), exponent: 1 + 2 * rng.unit(), rides: rng.int(20...60))
      }
      let ftp = Double(rng.int(-10...350))
      let (scored, method) = TrainingLoad.score(activity, ftp: ftp, profile: profile)
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject(["activity": activity, "ftp": ftp, "profile": profile]),
                               output: goldenObject(["activity": scored, "method": method.rawValue])))
    }
    try Golden.check("metrics/scoring", cases)
  }

  @Test func fitness() throws {
    var cases: [Golden.Case] = []
    let cal = Calendar.golden
    for (name, end) in M.fixtureEnds {
      let activities = M.activities(name)
      for (option, start, fitness, fatigue, days) in [
        ("full", cal.date(byAdding: .day, value: -130, to: end)!, 0.0, 0.0, 7.0),
        ("seeded", cal.date(byAdding: .day, value: -60, to: end)!, 30.0, 35.0, 4.0),
        ("slow", cal.date(byAdding: .day, value: -45, to: end)!, 50.0, 20.0, 12.0),
      ] {
        let series = FitnessModel.series(activities: activities, from: start, through: end, initialFitness: fitness,
                                         initialFatigue: fatigue, fatigueDays: days)
        cases.append(Golden.Case("\(name)-\(option)", input: goldenObject([
          "fixture": "activities-\(name)", "start": start, "end": end, "initialFitness": fitness, "initialFatigue": fatigue,
          "fatigueDays": days, "rampDays": 7,
        ]), output: goldenObject(["points": series.map(PointJSON.init), "rampRate": FitnessModel.rampRate(series)])))
      }
    }
    var rng = Golden.Seeded(state: 0xF17)
    for i in 0..<100 {
      let anchor = rng.pick([M.day(2026, 3, 20), M.day(2026, 10, 15), M.day(2026, 6, 1), M.day(2025, 12, 20)])
      let activities = (0..<rng.int(0...30)).map { n in
        Activity(id: "a\(n)", source: .zephyr, name: "R", sport: .ride,
                 startDate: anchor.addingTimeInterval(Double(rng.int(0...40 * 24)) * 3600 + Double(rng.int(0...59)) * 60),
                 durationSec: 3600, tss: rng.chance(0.1) ? nil : Double(rng.int(0...300)) / 2)
      }
      let start = anchor.addingTimeInterval(Double(rng.int(-48...240)) * 3600)
      let end = start.addingTimeInterval(Double(rng.int(-48...45 * 24)) * 3600)
      let fitness = Double(rng.int(0...100)) / 2, fatigue = Double(rng.int(0...140)) / 2
      let days = Double(rng.int(4...12))
      let rampDays = rng.int(1...10)
      let series = FitnessModel.series(activities: activities, from: start, through: end, initialFitness: fitness,
                                       initialFatigue: fatigue, fatigueDays: days)
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject([
        "activities": activities, "start": start, "end": end, "initialFitness": fitness, "initialFatigue": fatigue,
        "fatigueDays": days, "rampDays": rampDays,
      ]), output: goldenObject(["points": series.map(PointJSON.init), "rampRate": FitnessModel.rampRate(series, days: rampDays)])))
    }
    let forms = stride(from: -50.0, through: 20, by: 0.5).map { $0 }
    cases.append(Golden.Case("form-states", input: goldenObject(["forms": forms]),
                             output: forms.map { FormState(form: $0).rawValue }))
    let profiles = [AthleteProfile(maxHeartRate: 190), AthleteProfile(maxHeartRate: 177)]
      + [(165, 20.0), (150, 2.0), (171, 9.0)].map { hr, days in
        var p = AthleteProfile(maxHeartRate: 190)
        p.thresholdHeartRateOverride = hr
        p.fatigueDays = days
        return p
      }
    cases.append(Golden.Case("rider-constants", input: goldenObject(["profiles": profiles]),
                             output: profiles.map { [$0.thresholdHeartRate, $0.fatigueTimeConstant] }))
    try Golden.check("metrics/fitness", cases)
  }

  @Test func forecast() throws {
    var cases: [Golden.Case] = []
    let cal = Calendar.golden
    var rng = Golden.Seeded(state: 0xF0CA)
    for i in 0..<80 {
      let anchor = rng.pick([M.day(2026, 3, 16), M.day(2026, 10, 19), M.day(2026, 7, 6)])
      let monday = cal.startOfWeek(for: anchor)
      let todayDate = cal.date(byAdding: .day, value: rng.int(0...6), to: monday)!
      let weeks = (0..<rng.int(0...4)).map { w -> TrainingWeek in
        let start = cal.date(byAdding: .day, value: 7 * w, to: monday)!
        let sessions = (0..<rng.int(0...6)).map { n -> PlannedSession in
          let date = cal.date(byAdding: .day, value: rng.int(-1...7), to: start)!.addingTimeInterval(Double(rng.int(6...20)) * 3600)
          return PlannedSession(id: "s\(w)-\(n)", date: date,
                                kind: rng.chance(0.2) ? .strength(templateID: "str-foundation-a")
                                  : .ride(templateID: "endurance-90", variant: .outdoor),
                                plannedTSS: Double(rng.int(10...200)), durationMinutes: 60,
                                status: rng.pick([.planned, .planned, .planned, .completed, .skipped, .missed]),
                                isKey: false, activityID: rng.chance(0.15) ? "done" : nil)
        }
        return TrainingWeek(start: start, phase: .base, cycle: 1, weekInCycle: w + 1, targetTSS: 0, sessions: sessions)
      }
      let plan = TrainingPlan(anchor: monday, weeks: rng.chance(0.5) ? weeks : weeks.reversed())
      let today = FitnessPoint(date: todayDate.addingTimeInterval(Double(rng.int(0...23)) * 3600), tss: Double(rng.int(0...150)),
                               fitness: Double(rng.int(0...160)) / 2, fatigue: Double(rng.int(0...200)) / 2,
                               form: Double(rng.int(-60...30)))
      let end: Date? = rng.chance(0.25) ? cal.date(byAdding: .day, value: rng.int(-2...40), to: todayDate) : nil
      let days = Double(rng.pick([7, 7, 4, 10]))
      let points = FitnessForecast.project(from: today, plan: plan, through: end, fatigueDays: days)
      var input = goldenObject(["today": PointJSON(today), "plan": plan, "fatigueDays": days])
      if let end { input["end"] = AnyEncodable(end) }
      cases.append(Golden.Case("seeded-\(i)", input: input, output: points.map(PointJSON.init)))
    }
    try Golden.check("metrics/forecast", cases)
  }
}
