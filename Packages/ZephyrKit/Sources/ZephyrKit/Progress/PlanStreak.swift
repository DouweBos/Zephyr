import Foundation

/// Days the plan was kept: every session planned that day done, or a rest day rested. A rest day ridden easy still
/// counts as rested; only training that needs recovery breaks it. So the streak grows with rest, never by riding
/// every day.
public enum PlanStreak {
  /// One day of the plan and whether it was kept; nil for today while it's still open.
  public struct Day: Hashable, Sendable {
    public let date: Date
    public let kept: Bool?
  }

  /// Every day the plan covers, from its first week through today.
  public static func days(plan: TrainingPlan, activities: [Activity], now: Date, calendar: Calendar = .training) -> [Day] {
    let today = calendar.startOfDay(for: now)
    let hardDays = Set(activities.filter(SessionReview.needsRecovery).map { ISO8601.day($0.startDate, calendar: calendar) })
    var days: [Day] = []
    for week in plan.weeks.sorted(by: { $0.start < $1.start }) {
      for date in week.days where date <= today {
        let sessions = week.sessions(on: date, calendar: calendar).filter { $0.status != .skipped }
        let kept: Bool?
        if sessions.isEmpty {
          // A rest day is only settled once it's over.
          kept = date < today ? !hardDays.contains(ISO8601.day(date, calendar: calendar)) : nil
        } else if sessions.allSatisfy({ $0.status == .completed }) {
          kept = true
        } else {
          kept = date < today ? false : nil
        }
        days.append(Day(date: date, kept: kept))
      }
    }
    return days
  }

  /// Kept days in a row up to today (today counts once it's kept); a day the plan doesn't cover ends a run.
  public static func current(_ days: [Day], calendar: Calendar = .training) -> Int {
    var run = 0
    var expected: Date?
    for day in days.reversed() {
      if let expected, !calendar.isDate(day.date, inSameDayAs: expected) { break }
      expected = calendar.date(byAdding: .day, value: -1, to: day.date)
      guard let kept = day.kept else { continue }
      if !kept { break }
      run += 1
    }
    return run
  }

  /// The day each run first reached `length` kept days, oldest first.
  public static func milestones(_ days: [Day], length: Int, calendar: Calendar = .training) -> [Date] {
    var dates: [Date] = []
    var run = 0
    var previous: Date?
    for day in days {
      if let previous, calendar.days(from: previous, to: day.date) != 1 { run = 0 }
      previous = day.date
      switch day.kept {
      case true?:
        run += 1
        if run == length { dates.append(day.date) }
      case false?: run = 0
      case nil: break
      }
    }
    return dates
  }

  public static func best(_ days: [Day], calendar: Calendar = .training) -> Int {
    var best = 0
    var run = 0
    var previous: Date?
    for day in days {
      if let previous, calendar.days(from: previous, to: day.date) != 1 { run = 0 }
      previous = day.date
      if day.kept == true { run += 1 } else if day.kept == false { run = 0 }
      best = max(best, run)
    }
    return best
  }
}
