import Foundation
import Testing
@testable import ZephyrKit

struct WeatherTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var saturday: Date {
    calendar.nextDate(after: Date(timeIntervalSince1970: 1_767_000_000), matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)!
  }

  func hours(on day: Date, rain: Double, wind: Double = 10, temp: Double = 12) -> [HourlyForecast] {
    (0..<24).map { h in
      HourlyForecast(date: calendar.date(byAdding: .hour, value: h, to: calendar.startOfDay(for: day))!, temperatureC: temp,
                     precipitationChance: rain, windSpeedKph: wind, symbol: "cloud", condition: "")
    }
  }

  func session(on day: Date, key: Bool = false) -> PlannedSession {
    PlannedSession(date: calendar.startOfDay(for: day), kind: .ride(templateID: "end-120", variant: .outdoor),
                   plannedTSS: 90, durationMinutes: 120, isKey: key)
  }

  @Test func evaluatorFlagsEachThreshold() {
    let s = session(on: saturday)
    #expect(WeatherEvaluator.evaluate(session: s, forecast: hours(on: saturday, rain: 0.1), thresholds: .init()).passes)
    let wet = WeatherEvaluator.evaluate(session: s, forecast: hours(on: saturday, rain: 0.8), thresholds: .init())
    #expect(wet.issues == [.rain(chance: 0.8)])
    let all = WeatherEvaluator.evaluate(session: s, forecast: hours(on: saturday, rain: 0, wind: 50, temp: -3), thresholds: .init())
    #expect(all.issues.contains(.wind(kph: 50)) && all.issues.contains(.cold(celsius: -3)))
    let hot = WeatherEvaluator.evaluate(session: s, forecast: hours(on: saturday, rain: 0, temp: 36), thresholds: .init())
    #expect(hot.issues == [.heat(celsius: 36)])
  }

  @Test func weekendWindowIsMorning() {
    let window = WeatherEvaluator.window(for: session(on: saturday))
    #expect(calendar.component(.hour, from: window.start) == 9)
    #expect(window.duration == 7200)
  }

  @Test func optionsOfferIndoorStrengthAndADrierDay() {
    let sunday = calendar.date(byAdding: .day, value: 1, to: saturday)!
    let monday = calendar.startOfWeek(for: saturday)
    let s = session(on: saturday)
    let week = TrainingWeek(start: monday, phase: .base, cycle: 1, weekInCycle: 1, targetTSS: 400, sessions: [s])
    let forecast = hours(on: saturday, rain: 0.9) + hours(on: sunday, rain: 0.05)
    let options = SwapAdvisor.options(for: s, in: week, profile: Fixtures.athlete, forecast: forecast, today: monday)
    #expect(options.map(\.kind) == [.indoor, .strength, .move])
    var noTrainer = Fixtures.athlete
    noTrainer.hasSmartTrainer = false
    #expect(SwapAdvisor.options(for: s, in: week, profile: noTrainer, forecast: forecast, today: monday).first?.kind == .strength)
  }

  @Test func swapsAreReversible() throws {
    let monday = calendar.startOfWeek(for: saturday)
    let sunday = calendar.date(byAdding: .day, value: 1, to: saturday)!
    let s = session(on: saturday)
    let other = PlannedSession(date: sunday, kind: .ride(templateID: "end-90", variant: .outdoor), plannedTSS: 60, durationMinutes: 90, isKey: false)
    let week = TrainingWeek(start: monday, phase: .base, cycle: 1, weekInCycle: 1, targetTSS: 400, sessions: [s, other])
    for option in [SwapOption.indoor, .strength(templateID: "str-foundation-a", tss: 40), .move(to: sunday, verdict: .init(issues: [], hours: []))] {
      let swapped = SwapAdvisor.apply(option, to: s.id, in: week, reason: "Rain", profile: Fixtures.athlete)
      #expect(swapped != week)
      let changed = try #require(swapped.sessions.first { $0.id == s.id })
      #expect(changed.swap?.kind == option.kind)
      #expect(SwapAdvisor.revert(s.id, in: swapped) == week)
    }
    let indoor = SwapAdvisor.apply(.indoor, to: s.id, in: week, reason: "Rain", profile: Fixtures.athlete)
    #expect(indoor.sessions[0].kind.variant == .indoor)
    #expect(indoor.sessions[0].durationMinutes < 120)
  }

  @Test func strengthSwapIsLoadEquivalent() throws {
    let pick = try #require(StrengthLibrary.closest(toTSS: 45, preferring: .foundation))
    #expect(abs(pick.estimatedTSS - 45) < 25)
  }
}
