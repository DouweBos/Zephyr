import Foundation

/// Deterministic, realistic data: a rider four months into training, with rides, strength sessions and a forecast
/// that rains on the next outdoor session. Used by previews, tests and `-ZephyrMock YES`.
public enum Fixtures {
  public static let athlete = AthleteProfile(
    name: "Sam", focus: .allRound, weeklyHours: 9, equipment: .home, hasSmartTrainer: true, weightKg: 71,
    maxHeartRate: 189, restingHeartRate: 48, strengthPerWeek: 2)

  /// A small seeded generator, so every launch shows the same history.
  struct Random {
    var state: UInt64
    mutating func next() -> Double {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Double(state >> 11) / Double(1 << 53)
    }
    mutating func range(_ low: Double, _ high: Double) -> Double { low + (high - low) * next() }
  }

  /// Rider's power-duration model; CP creeps up over the months as fitness builds.
  static func meanMax(cp: Double, wPrime: Double, pmax: Double, effort: Double, durationSec: Int) -> [Int: Double] {
    var curve: [Int: Double] = [:]
    for d in PowerCurve.durations where d <= durationSec {
      let t = Double(d)
      // Morton's three-parameter model, scaled by how hard the ride went.
      let model = wPrime / (t + wPrime / (pmax - cp)) + cp * (t > 1800 ? pow(1800 / t, 0.07) : 1)
      curve[d] = (model * effort).rounded()
    }
    return curve
  }

  /// About 17 weeks of riding up to yesterday, with one live-recorded ride carrying full streams.
  public static func activities(endingAt end: Date = .now, calendar: Calendar = .training) -> [Activity] {
    var rng = Random(state: 0x5EED_2026)
    var result: [Activity] = []
    let ftpThen = 248.0
    let today = calendar.startOfDay(for: end)
    let pattern: [(Weekday, String, Int, Double)] = [
      (.tuesday, "Sweet Spot 3×12", 75, 0.86), (.wednesday, "Easy Spin", 50, 0.6), (.thursday, "VO2max 5×4", 70, 0.9),
      (.saturday, "Long Ride", 190, 0.7), (.sunday, "Endurance", 120, 0.68),
    ]
    for dayOffset in stride(from: 120, through: 1, by: -1) {
      guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
      let weekday = Weekday(date: date, calendar: calendar)
      let progress = 1 - Double(dayOffset) / 120
      let cp = ftpThen + 22 * progress
      let recoveryWeek = (dayOffset / 7) % 4 == 0
      if let (_, name, minutes, intensity) = pattern.first(where: { $0.0 == weekday }), rng.next() > 0.12 {
        let scale = recoveryWeek ? 0.65 : 1
        let duration = Int(Double(minutes) * scale * rng.range(0.9, 1.1)) * 60
        let np = cp * intensity * rng.range(0.96, 1.04) * (recoveryWeek ? 0.92 : 1)
        let start = calendar.date(bySettingHour: weekday.rawValue >= 6 ? 9 : 18, minute: 5, second: 0, of: date) ?? date
        let indoor = weekday == .tuesday || weekday == .thursday
        let effort = name.contains("VO2") || name.contains("Sweet") ? rng.range(0.95, 1.0) : rng.range(0.82, 0.9)
        var activity = Activity(
          id: "fixture-\(dayOffset)", source: indoor ? .zwift : (dayOffset % 3 == 0 ? .garmin : .strava),
          externalId: "\(9_000_000 + dayOffset)", name: indoor ? "Zwift - \(name)" : name, sport: indoor ? .virtualRide : .ride,
          startDate: start, durationSec: duration, movingSec: duration - (indoor ? 0 : 300),
          distanceM: indoor ? Double(duration) * 9.2 : Double(duration) * 8.1, elevationM: indoor ? 120 : Double(duration) / 9,
          avgPower: np * 0.92, normalizedPower: np, avgHeartRate: 128 + intensity * 30, maxHeartRate: 168 + intensity * 12,
          avgCadence: 88, kilojoules: np * 0.92 * Double(duration) / 1000,
          meanMax: meanMax(cp: cp, wPrime: 19_500, pmax: 1_050, effort: effort, durationSec: duration))
        activity.tss = TrainingLoad.tss(durationSec: activity.movingSec ?? duration, normalizedPower: np, ftp: cp * CriticalPower.ftpFactor)
        result.append(activity)
      }
      if (weekday == .monday || weekday == .friday) && !recoveryWeek && rng.next() > 0.2 {
        result.append(strengthActivity(on: date, templateID: weekday == .monday ? "str-foundation-a" : "str-foundation-b",
                                       index: dayOffset, calendar: calendar))
      }
    }
    result.append(recordedRide(on: calendar.date(byAdding: .day, value: -2, to: today) ?? today, calendar: calendar))
    return result.sorted { $0.startDate < $1.startDate }
  }

  static func strengthActivity(on date: Date, templateID: String, index: Int, calendar: Calendar) -> Activity {
    let template = StrengthLibrary.session(id: templateID)!
    let start = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: date) ?? date
    let exercises = template.exercises.map { item in
      let loaded = StrengthLibrary.exercise(id: item.exerciseID)?.variant(for: .home).isLoaded ?? false
      return ExerciseLog(exerciseID: item.exerciseID, sets: (0..<item.sets).map { _ in
        SetLog(reps: item.reps, weightKg: loaded ? 16 + Double(index % 3) * 4 : 0, rpe: item.rpe)
      })
    }
    let log = StrengthLog(id: "strength-\(index)", templateID: templateID, performedAt: start,
                          durationMinutes: template.durationMinutes, exercises: exercises)
    var activity = Activity(id: "fixture-strength-\(index)", source: .zephyr, name: template.name, sport: .strength,
                            startDate: start, durationSec: template.durationMinutes * 60, strength: log)
    activity.tss = StrengthLoad.estimate(log: log, template: template)
    return activity
  }

  /// A Zephyr-recorded indoor ride with per-second streams, so the session detail has charts to show.
  public static func recordedRide(on date: Date, calendar: Calendar = .training) -> Activity {
    let template = WorkoutLibrary.template(id: "ss-3x12") ?? WorkoutLibrary.all[0]
    let player = WorkoutPlayer(template: template, ftp: 265)
    var rng = Random(state: 42)
    var hr = 100.0
    var power: [Double] = [], heart: [Double] = [], cadence: [Double] = []
    for second in 0..<player.totalSec {
      let interval = player.intervals.first { second < $0.endSec }
      let target = interval.map { $0.target(at: second - $0.startSec).rounded() } ?? 150
      let watts = max(0, target + rng.range(-12, 12))
      hr += (95 + watts * 0.28 - hr) / 25
      power.append(watts)
      heart.append(hr.rounded())
      cadence.append((88 + rng.range(-4, 4)).rounded())
    }
    let start = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: date) ?? date
    let streams = ActivityStreams(time: Array(0..<power.count), power: power, heartRate: heart, cadence: cadence)
    let ride = Activity(id: "fixture-recorded", source: .zephyr, name: template.name, sport: .virtualRide, startDate: start,
                        durationSec: power.count, avgHeartRate: heart.reduce(0, +) / Double(heart.count), maxHeartRate: heart.max(),
                        avgCadence: cadence.reduce(0, +) / Double(cadence.count), kilojoules: power.reduce(0, +) / 1000,
                        streams: streams)
    var activity = TrainingLoad.score(ride, ftp: 265, profile: athlete).0
    activity.id = "fixture-recorded"
    return activity
  }

  /// Hourly forecast for the next ten days: rain and wind on the weekend mornings of the first week (today's included,
  /// so whatever the weekday there's a wet weekend ride ahead) and tomorrow evening.
  public static func forecast(from start: Date = .now, calendar: Calendar = .training) -> [HourlyForecast] {
    var rng = Random(state: 7)
    let first = calendar.startOfDay(for: start)
    let firstWeek = first.addingTimeInterval(7 * 86_400)
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: first) ?? first
    return (0..<(24 * 10)).compactMap { hour in
      guard let date = calendar.date(byAdding: .hour, value: hour, to: first) else { return nil }
      let h = Double(calendar.component(.hour, from: date))
      let wet = date < firstWeek && [.saturday, .sunday].contains(Weekday(date: date, calendar: calendar)) && (6...14).contains(h)
        || calendar.isDate(date, inSameDayAs: tomorrow) && (15...21).contains(h)
      let temp = 9 + 6 * sin((h - 9) / 24 * 2 * .pi) + rng.range(-1, 1)
      return HourlyForecast(
        date: date, temperatureC: temp.rounded(), precipitationChance: wet ? rng.range(0.7, 0.9) : rng.range(0, 0.2),
        precipitationMM: wet ? rng.range(1, 4) : 0, windSpeedKph: wet ? rng.range(30, 42) : rng.range(8, 18),
        symbol: wet ? "cloud.heavyrain" : (h < 7 || h > 19 ? "moon" : "cloud.sun"),
        condition: wet ? "Heavy rain" : "Partly cloudy")
    }
  }
}
