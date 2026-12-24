import Foundation

public enum WeatherEvaluator {
  /// When a session would start: evenings on weekdays, mornings at the weekend.
  public static func startHour(for date: Date, calendar: Calendar = .training) -> Int {
    let day = Weekday(date: date, calendar: calendar)
    return day == .saturday || day == .sunday ? 9 : 17
  }

  public static func window(for session: PlannedSession, calendar: Calendar = .training) -> DateInterval {
    let start = calendar.date(bySettingHour: startHour(for: session.date), minute: 0, second: 0, of: session.date) ?? session.date
    return DateInterval(start: start, duration: TimeInterval(max(session.durationMinutes, 30) * 60))
  }

  /// Checks every forecast hour that overlaps the window against the thresholds; the worst hour counts.
  public static func evaluate(window: DateInterval, forecast: [HourlyForecast], thresholds: WeatherThresholds) -> WeatherVerdict {
    let hours = forecast.filter { hour in
      hour.date < window.end && hour.date.addingTimeInterval(3600) > window.start
    }
    guard !hours.isEmpty else { return WeatherVerdict(issues: [], hours: []) }
    var issues: [WeatherIssue] = []
    if let rain = hours.map(\.precipitationChance).max(), rain > thresholds.maxRainChance {
      issues.append(.rain(chance: rain))
    }
    if let wind = hours.map(\.windSpeedKph).max(), wind > thresholds.maxWindKph {
      issues.append(.wind(kph: wind))
    }
    if let cold = hours.map(\.temperatureC).min(), cold < thresholds.minTempC {
      issues.append(.cold(celsius: cold))
    }
    if let heat = hours.map(\.temperatureC).max(), heat > thresholds.maxTempC {
      issues.append(.heat(celsius: heat))
    }
    return WeatherVerdict(issues: issues, hours: hours)
  }

  public static func evaluate(session: PlannedSession, forecast: [HourlyForecast], thresholds: WeatherThresholds) -> WeatherVerdict {
    evaluate(window: window(for: session), forecast: forecast, thresholds: thresholds)
  }
}
