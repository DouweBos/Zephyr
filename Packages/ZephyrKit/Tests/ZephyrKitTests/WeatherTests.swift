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

  @Test func strengthSwapIsLoadEquivalent() throws {
    let pick = try #require(StrengthLibrary.closest(toTSS: 45, preferring: .foundation))
    #expect(abs(pick.estimatedTSS - 45) < 25)
  }
}
