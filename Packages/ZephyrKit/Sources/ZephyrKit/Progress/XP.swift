import Foundation

/// The XP one activity earned: time trained, and a bonus when it was a planned session done as planned.
nonisolated public struct XPAward: Codable, Hashable, Sendable, Identifiable {
  /// Why the bonus was (or wasn't) given.
  public enum Bonus: String, Codable, Sendable {
    /// Not a planned session, or ridden off its plan: time counts, nothing more.
    case none
    /// A planned session done within its planned load.
    case onPlan
    /// A planned workout ridden in Zephyr with its intervals on target.
    case nailed

    public var title: String {
      switch self {
      case .none: "Time trained"
      case .onPlan: "On plan"
      case .nailed: "Nailed it"
      }
    }
  }

  public let activityID: String
  public let date: Date
  public let base: Int
  public let bonus: Bonus
  public let bonusXP: Int
  /// A Zephyr Ride event finished, when it didn't override the plan.
  public var eventXP = 0

  public var id: String { activityID }
  public var total: Int { base + bonusXP + eventXP }
}

/// Rides and strength earn XP for the time trained; riding the plan as planned earns more. Nothing ever costs XP.
public enum XPRules {
  /// XP per minute trained.
  public static let perMinute = 10
  /// Minutes a day that earn XP; past this, time keeps counting for fitness but not for levels.
  public static let dailyMinutesCap = 300
  /// Share of the base added for a planned session done within its load.
  public static let onPlanBonus = 0.5
  /// Share added when the workout's intervals were on target too.
  public static let nailedBonus = 1.0
  /// Interval compliance a planned workout needs for its on-plan bonus at all.
  public static let onPlanCompliance = 0.85
  /// Interval compliance for the bigger bonus.
  public static let nailedCompliance = 0.95
  /// Share of the base added for finishing an event that fit the plan (or rode on a day with nothing planned).
  public static let eventBonus = 0.25

  /// Every activity's award, oldest first. `session` finds the planned session an activity completed.
  public static func awards(
    for activities: [Activity], session: (Activity) -> PlannedSession?, calendar: Calendar = .training
  ) -> [XPAward] {
    var minutesByDay: [String: Int] = [:]
    return activities.sorted { $0.startDate < $1.startDate }.compactMap { activity in
      guard activity.sport.isRide || activity.sport == .strength else { return nil }
      let day = ISO8601.day(activity.startDate, calendar: calendar)
      let minutes = (activity.movingSec ?? activity.durationSec) / 60
      let counted = max(0, min(minutes, dailyMinutesCap - minutesByDay[day, default: 0]))
      minutesByDay[day, default: 0] += minutes
      let base = counted * perMinute
      let bonus = bonus(activity, session: session(activity))
      let share = switch bonus {
      case .none: 0.0
      case .onPlan: onPlanBonus
      case .nailed: nailedBonus
      }
      let planned = session(activity)
      let event = activity.eventResult != nil && (planned == nil || bonus != .none)
      return XPAward(activityID: activity.id, date: activity.startDate, base: base, bonus: bonus,
                     bonusXP: Int((Double(base) * share).rounded()), eventXP: event ? Int((Double(base) * eventBonus).rounded()) : 0)
    }
  }

  /// A planned session earns its bonus when it was done as planned: strength by being done, a ride within 80–120% of
  /// its planned load (its own part of a longer ride) and, ridden in Zephyr, with its intervals on target.
  public static func bonus(_ activity: Activity, session: PlannedSession?) -> XPAward.Bonus {
    guard let session, session.status == .completed else { return .none }
    if session.kind.isStrength { return activity.sport == .strength ? .onPlan : .none }
    guard activity.sport.isRide, session.plannedTSS > 0 else { return .none }
    let tss = activity.sessionTSS ?? activity.tss ?? 0
    guard WorkoutCompliance.loadBand.contains(tss / session.plannedTSS) else { return .none }
    guard let score = activity.compliance?.score else { return .onPlan }
    if score >= nailedCompliance { return .nailed }
    return score >= onPlanCompliance ? .onPlan : .none
  }
}
