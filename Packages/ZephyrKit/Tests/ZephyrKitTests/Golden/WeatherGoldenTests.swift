import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for the weather: verdicts on sessions, the swaps offered, applying and reverting them, over the fixture
/// forecast and seeded ones.
struct WeatherGoldenTests {
  init() { TestCatalog.load() }

  typealias G = PlanningGolden

  static func issue(_ issue: WeatherIssue) -> [String: AnyEncodable] {
    switch issue {
    case .rain(let chance): goldenObject(["kind": "rain", "chance": chance, "title": issue.title])
    case .wind(let kph): goldenObject(["kind": "wind", "kph": kph, "title": issue.title])
    case .cold(let celsius): goldenObject(["kind": "cold", "celsius": celsius, "title": issue.title])
    case .heat(let celsius): goldenObject(["kind": "heat", "celsius": celsius, "title": issue.title])
    }
  }

  static func verdict(_ v: WeatherVerdict) -> [String: AnyEncodable] {
    goldenObject(["issues": v.issues.map(issue), "hours": v.hours.map(\.date)])
  }

  static func option(_ o: SwapOption) -> [String: AnyEncodable] {
    switch o {
    case .indoor: goldenObject(["kind": "indoor", "id": o.id])
    case .strength(let id, let tss): goldenObject(["kind": "strength", "templateID": id, "tss": tss, "id": o.id])
    case .move(let date, let v): goldenObject(["kind": "move", "to": date, "verdict": verdict(v), "id": o.id])
    }
  }

  @Test func swaps() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_B001)
    for n in 0..<80 {
      let start = G.randomMonday(&rng)
      var profile = G.randomProfile(&rng, around: start)
      profile.weather = WeatherThresholds(maxRainChance: Double(rng.int(3...8)) / 10, maxWindKph: Double(rng.int(20...45)),
                                          minTempC: Double(rng.int(-4...8)), maxTempC: Double(rng.int(26...36)))
      let week = G.randomWeek(&rng, profile: profile, start: start)
      let today = G.day(rng.int(0...6), from: start).addingTimeInterval(Double(rng.pick([7, 13]) * 3600))
      let weekEnd = G.day(7, from: start)
      let forecast = (n % 4 == 0 ? Fixtures.forecast(from: today, calendar: .training) : G.randomForecast(&rng, from: today))
        .filter { $0.date < weekEnd }
      let outcomes = week.sessions.map { session -> [String: AnyEncodable] in
        let options = SwapAdvisor.options(for: session, in: week, profile: profile, forecast: forecast, today: today)
        let applied = options.map { SwapAdvisor.apply($0, to: session.id, in: week, reason: "Rain", profile: profile, now: G.stamp) }
        return goldenObject([
          "session": session.id,
          "verdict": Self.verdict(WeatherEvaluator.evaluate(session: session, forecast: forecast, thresholds: profile.weather)),
          "options": options.map(Self.option),
          "applied": applied,
          "reverted": applied.map { SwapAdvisor.revert(session.id, in: $0) == week },
        ])
      }
      cases.append(Golden.Case("swaps-\(n)", input: goldenObject(["week": week, "profile": profile, "today": today, "forecast": forecast]),
                               output: outcomes))
    }
    // The tests' Saturday ride: wet Saturday, dry Sunday.
    let saturday = G.day(5)
    let hours = { (day: Date, rain: Double, wind: Double, temp: Double) in
      (0..<24).map { h in
        HourlyForecast(date: G.calendar.date(byAdding: .hour, value: h, to: G.calendar.startOfDay(for: day))!, temperatureC: temp,
                       precipitationChance: rain, windSpeedKph: wind, symbol: "cloud", condition: "")
      }
    }
    let ride = PlannedSession(id: "sat", date: saturday, kind: .ride(templateID: "end-120", variant: .outdoor), plannedTSS: 90,
                              durationMinutes: 120, isKey: false)
    let other = PlannedSession(id: "sun", date: G.day(6), kind: .ride(templateID: "end-90", variant: .outdoor), plannedTSS: 60,
                               durationMinutes: 90, isKey: false)
    let week = TrainingWeek(start: G.monday, phase: .base, cycle: 1, weekInCycle: 1, targetTSS: 400, sessions: [ride, other])
    var fixture = Fixtures.athlete
    fixture.updatedAt = G.stamp
    for (name, forecast) in [
      ("wet-saturday", hours(saturday, 0.9, 10, 12) + hours(G.day(6), 0.05, 10, 12)),
      ("windy-cold", hours(saturday, 0, 50, -3) + hours(G.day(6), 0, 50, -3)),
      ("hot", hours(saturday, 0, 10, 36) + hours(G.day(6), 0, 10, 12)),
      ("dry", hours(saturday, 0.1, 10, 12) + hours(G.day(6), 0.1, 10, 12)),
    ] {
      for trainer in [true, false] {
        var profile = fixture
        profile.hasSmartTrainer = trainer
        let options = SwapAdvisor.options(for: ride, in: week, profile: profile, forecast: forecast, today: G.monday)
        let applied = options.map { SwapAdvisor.apply($0, to: ride.id, in: week, reason: "Rain", profile: profile, now: G.stamp) }
        cases.append(Golden.Case("\(name)-\(trainer)", input: goldenObject(["week": week, "profile": profile, "today": G.monday,
                                                                             "forecast": forecast]), output: [goldenObject([
          "session": ride.id,
          "verdict": Self.verdict(WeatherEvaluator.evaluate(session: ride, forecast: forecast, thresholds: profile.weather)),
          "options": options.map(Self.option),
          "applied": applied,
          "reverted": applied.map { SwapAdvisor.revert(ride.id, in: $0) == week },
        ])]))
      }
    }
    try Golden.check("weather/swaps", cases)
  }
}
