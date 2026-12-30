import Foundation

/// Why the rider can't train.
public enum BreakReason: String, Codable, CaseIterable, Sendable, Identifiable {
  case sick, injured, travelling

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .sick: "Sick"
    case .injured: "Injured"
    case .travelling: "Travelling"
    }
  }

  /// "while you're sick".
  public var phrase: String {
    switch self {
    case .sick: "sick"
    case .injured: "injured"
    case .travelling: "away"
    }
  }

  public var symbol: String {
    switch self {
    case .sick: "thermometer.medium"
    case .injured: "bandage"
    case .travelling: "suitcase"
    }
  }
}

/// A spell off the bike: from its first day until the rider says they're back (nil while it lasts).
public struct PlanBreak: Codable, Hashable, Sendable {
  public var reason: BreakReason
  public var start: Date
  /// The first day back; nil while it lasts.
  public var end: Date?

  public init(reason: BreakReason, start: Date, end: Date? = nil) {
    self.reason = reason
    self.start = start
    self.end = end
  }

  public var isOngoing: Bool { end == nil }

  /// Whether `day` falls in the break; an ongoing one covers every day from its start.
  public func contains(_ day: Date, calendar: Calendar = .training) -> Bool {
    let day = calendar.startOfDay(for: day)
    return day >= start && end.map { day < $0 } ?? true
  }

  /// Days off, up to `today` while it lasts.
  public func daysOff(today: Date, calendar: Calendar = .training) -> Int {
    max(0, calendar.days(from: start, to: end ?? calendar.startOfDay(for: today)))
  }
}

extension AthleteProfile {
  /// The break covering `date`, if any.
  public func activeBreak(on date: Date, calendar: Calendar = .training) -> PlanBreak? {
    breaks?.last { $0.contains(date, calendar: calendar) }
  }

  /// The ongoing break, if the rider hasn't said they're back.
  public var ongoingBreak: PlanBreak? { breaks?.last(where: \.isOngoing) }

  /// The days the rider marked off, as `YYYY-MM-DD`, up to `today`, for readiness to leave out of its baselines.
  public func breakDays(through today: Date, calendar: Calendar = .training) -> Set<String> {
    let last = calendar.startOfDay(for: today)
    var days = Set<String>()
    for spell in breaks ?? [] {
      var day = spell.start
      while day <= last, spell.contains(day, calendar: calendar) {
        days.insert(ISO8601.day(day, calendar: calendar))
        guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
        day = next
      }
    }
    return days
  }
}

/// Get back into it: how long the rider was off. The longer, the lower the comeback starts.
public enum ComebackBreak: String, Codable, CaseIterable, Sendable, Identifiable {
  case underAMonth, oneToThreeMonths, overThreeMonths

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .underAMonth: "Under a month"
    case .oneToThreeMonths: "1 to 3 months"
    case .overThreeMonths: "Over 3 months"
    }
  }

  /// TSS an hour of weekly hours the comeback starts from with no history: most of the loss comes in the first
  /// months off and then levels out, so the longest breaks start where a new rider does.
  public var startingTSSPerHour: Double {
    switch self {
    case .underAMonth: 38
    case .oneToThreeMonths: 35
    case .overThreeMonths: 30
    }
  }
}
