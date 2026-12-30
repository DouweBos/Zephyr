import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for FTP prediction and its log, the fitted fatigue constant and RPE calibration.
struct PredictionGoldenTests {
  init() { TestCatalog.load() }
  typealias M = MetricsGolden

  struct PredictionJSON: Encodable {
    let date: Date, low: Double, high: Double, fitnessChange: Double, basis: String
    init(_ p: FTPPrediction) { (date, low, high, fitnessChange, basis) = (p.date, p.low, p.high, p.fitnessChange, p.basis.rawValue) }
  }

  struct TuningJSON: Encodable {
    let response: Double, estimateError: Double, checked: Int, hitRate: Double
    init(_ t: FTPPredictionTuning) { (response, estimateError, checked, hitRate) = (t.response, t.estimateError, t.checked, t.hitRate) }
  }

  static let today = M.day(2026, 3, 26)

  static func points(_ rng: inout Golden.Seeded, days: Int, from start: Double, to end: Double, endingAt last: Date) -> [FitnessPoint] {
    let cal = Calendar.golden
    let wobble = Double(rng.int(0...4))
    return (0..<days).map { index in
      let value = start + (end - start) * Double(index) / Double(max(days - 1, 1)) + wobble * Double(index % 5 - 2) / 2
      return FitnessPoint(date: cal.date(byAdding: .day, value: index - days + 1, to: last)!, tss: value, fitness: value,
                          fatigue: value, form: 0)
    }
  }

  @Test func prediction() throws {
    var cases: [Golden.Case] = []
    let cal = Calendar.golden
    var rng = Golden.Seeded(state: 0xF7E)
    for i in 0..<150 {
      let days = rng.int(20...130)
      let fitness = Self.points(&rng, days: days, from: Double(rng.int(10...80)), to: Double(rng.int(10...80)), endingAt: Self.today)
      let response = Double(rng.int(-20...100)) / 10
      let history = (0..<rng.int(0...18)).reversed().compactMap { offset -> (Date, Double)? in
        let date = cal.date(byAdding: .day, value: -7 * offset, to: Self.today)!.addingTimeInterval(Double(rng.int(0...20)) * 3600)
        let f = fitness.first { cal.isDate($0.date, inSameDayAs: date) }?.fitness ?? Double(rng.int(20...60))
        return (date, (200 + response * f).rounded())
      }
      let daily = Double(rng.int(0...120))
      var ahead = [fitness.last!]
      var f = fitness.last!.fitness
      for index in 0..<rng.int(0...40) {
        f += (daily - f) / 42
        ahead.append(FitnessPoint(date: cal.date(byAdding: .day, value: index + 1, to: Self.today)!, tss: daily, fitness: f, fatigue: f, form: 0))
      }
      let tuning: FTPPredictionTuning? = rng.chance(0.3)
        ? FTPPredictionTuning(response: Double(rng.int(1...6)) / 1000, estimateError: Double(rng.int(2...8)) / 100, checked: 20, hitRate: 0.5) : nil
      let ftp = Double(rng.int(-10...330))
      let prediction = FTPPredictor.predict(currentFTP: ftp, history: history, fitness: fitness, forecast: ahead, tuning: tuning)
      let (r, basis) = FTPPredictor.riderResponse(history: history, fitness: fitness, typical: tuning?.response ?? FTPPredictor.typicalResponse,
                                                   calendar: cal)
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject([
        "currentFTP": ftp, "history": history.map { DatedWatts(date: $0.0, watts: $0.1) }, "fitness": fitness.map(PointJSON.init),
        "forecast": ahead.map(PointJSON.init), "tuning": tuning.map(TuningJSON.init),
      ]), output: goldenObject(["prediction": prediction.map(PredictionJSON.init), "response": r, "basis": basis.rawValue])))
    }
    try Golden.check("metrics/ftp-prediction", cases)
  }

  struct LogStep: Encodable {
    let today: Date, prediction: PredictionJSON?, currentFTP: Double, eFTP: Double
  }

  @Test func predictionLog() throws {
    var cases: [Golden.Case] = []
    let cal = Calendar.golden
    var rng = Golden.Seeded(state: 0x106)
    for i in 0..<40 {
      var records: [FTPPredictionRecord] = []
      var steps: [LogStep] = []
      var after: [AnyEncodable] = []
      var day = rng.int(0...6)
      for _ in 0..<rng.int(1...40) {
        day += rng.int(1...9)
        let date = cal.date(byAdding: .day, value: day, to: Self.today)!.addingTimeInterval(Double(rng.int(0...23)) * 3600)
        let prediction = rng.chance(0.85) ? FTPPrediction(date: cal.date(byAdding: .day, value: 28, to: date)!, low: Double(rng.int(230...260)),
                                                          high: Double(rng.int(261...300)), fitnessChange: Double(rng.int(-20...20)),
                                                          basis: .typical) : nil
        let current = Double(rng.int(-5...300)), eftp = Double(rng.int(-5...300))
        let changed = FTPPredictionLog.update(&records, prediction: prediction, currentFTP: current, eFTP: eftp, today: date)
        steps.append(LogStep(today: date, prediction: prediction.map(PredictionJSON.init), currentFTP: current, eFTP: eftp))
        after.append(AnyEncodable(goldenObject(["changed": changed, "count": records.count, "last": records.last])))
      }
      cases.append(Golden.Case("log-\(i)", input: goldenObject(["steps": steps]), output: goldenObject([
        "after": after, "records": records, "tuning": FTPPredictionLog.tuning(records).map(TuningJSON.init),
        "hits": records.map(\.isHit),
      ])))
    }
    for i in 0..<60 {
      let records = (0..<rng.int(15...40)).map { _ -> FTPPredictionRecord in
        var record = FTPPredictionRecord(made: "2026-01-01", target: "2026-01-29", eFTP: 250, lowChange: Double(rng.int(-80...0)) / 1000,
                                         highChange: Double(rng.int(0...80)) / 1000, fitnessChange: Double(rng.int(-15...15)))
        if rng.chance(0.85) { record.actualChange = Double(rng.int(-100...100)) / 1000 }
        return record
      }
      cases.append(Golden.Case("tuning-\(i)", input: goldenObject(["records": records]),
                               output: goldenObject(["tuning": FTPPredictionLog.tuning(records).map(TuningJSON.init)])))
    }
    try Golden.check("metrics/ftp-prediction-log", cases)
  }

  /// FatigueFitTests' history: 20-minute power following form with a fatigue constant of `trueDays`, plus noise.
  static func fatigueHistory(days: Int, trueDays: Double, now: Date, skip: Int) -> [Activity] {
    let cal = Calendar.golden
    let start = cal.date(byAdding: .day, value: -days, to: now)!
    var fitness = 40.0, fatigue = 40.0
    var rides: [Activity] = []
    for day in 0..<days {
      let week = day / 7
      let tss = week % 4 == 3 ? 20.0 : week % 4 == 2 ? 110 : 70 + Double((day * 37) % 30)
      let form = fitness - fatigue
      fitness += (tss - fitness) / 42
      fatigue += (tss - fatigue) / trueDays
      guard skip == 0 || day % skip != 0 else { continue }
      let date = cal.date(byAdding: .day, value: day, to: start)!.addingTimeInterval(9 * 3600)
      let twenty = (260 * (1 + 0.006 * form + 0.02 * Double((day * 7919) % 101 - 50) / 50) * 4).rounded() / 4
      rides.append(Activity(id: "d\(day)", source: .zephyr, name: "Ride", sport: .ride, startDate: date, durationSec: 3600,
                            tss: tss, meanMax: [300: (twenty * 1.15 * 4).rounded() / 4, 1200: twenty]))
    }
    return rides
  }

  @Test func fatigueFit() throws {
    var cases: [Golden.Case] = []
    let now = M.day(2026, 6, 1)
    for (days, trueDays, skip) in [(400, 11.0, 0), (300, 11.0, 0), (400, 7.0, 0), (380, 5.0, 3), (420, 9.0, 4), (370, 12.0, 2)] {
      let rides = Self.fatigueHistory(days: days, trueDays: trueDays, now: now, skip: skip)
      let performances = FatigueFit.performances(rides, calendar: .golden)
      cases.append(Golden.Case("history-\(days)-\(Int(trueDays))-\(skip)", input: goldenObject(["activities": rides, "now": now]),
                               output: goldenObject(["fit": FatigueFit.fit(activities: rides, now: now),
                                                     "performances": performances.map { DatedWatts(date: $0.0, watts: $0.1) }])))
    }
    var rng = Golden.Seeded(state: 0xFA7)
    for i in 0..<40 {
      let rows = (0..<rng.int(0...30)).map { _ in [Double(rng.int(0...100)), Double(rng.int(0...120)), Double(rng.int(150...350))] }
      cases.append(Golden.Case("explained-\(i)", input: goldenObject(["rows": rows]),
                               output: FatigueFit.explained(rows.map { ($0[0], $0[1], $0[2]) })))
    }
    try Golden.check("metrics/fatigue-fit", cases)
  }

  @Test func rpeCalibration() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x2BE)
    let start = M.day(2026, 1, 5, hour: 18)
    for i in 0..<80 {
      let scale = 0.4 + rng.unit() * 1.3, exponent = 0.8 + rng.unit() * 2.4
      let flat = rng.chance(0.15)
      let activities = (0..<rng.int(0...40)).map { n -> Activity in
        let rpe = flat ? 6.0 : Double(rng.int(0...11))
        let hours = Double(rng.int(1...12)) / 4
        var ride = Activity(id: "r\(n)", source: .zephyr, name: "Ride", sport: rng.pick([.ride, .ride, .virtualRide, .strength]),
                            startDate: start.addingTimeInterval(Double(n) * 86_400), durationSec: Int(hours * 3600),
                            movingSec: rng.chance(0.2) ? Int(hours * 3000) : nil, avgPower: rng.chance(0.9) ? 200 : nil,
                            tss: rng.chance(0.95) ? (hours * 100 * scale * pow(max(rpe, 1) / 10, exponent) * (0.9 + 0.2 * rng.unit()) * 8).rounded() / 8 : nil)
        ride.sessionRPE = rng.chance(0.85) ? rpe : nil
        return ride
      }
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject(["activities": activities]), output: goldenObject([
        "fit": RPECalibration.fit(activities: activities), "rated": RPECalibration.ratedRides(activities),
      ])))
    }
    try Golden.check("metrics/rpe-calibration", cases)
  }
}
