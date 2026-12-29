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

/// The easing back in after a break: load starts lower and climbs back over as many days as were missed, and the
/// first half stays easy.
public struct ReturnRamp: Hashable, Sendable {
  /// The first day back.
  public let start: Date
  public let daysOff: Int

  /// Fewer days off than this come back as planned: most illnesses cost a day or two at most.
  public static let minimumDaysOff = 3
  public static let maximumDays = 21

  /// How many days the ramp lasts: one for each day missed, up to three weeks.
  public var length: Int { min(daysOff, Self.maximumDays) }

  /// The share of normal load the first day back plans: lower the longer the break.
  public var startShare: Double {
    switch daysOff {
    case ...7: 0.7
    case ...14: 0.6
    default: 0.5
    }
  }

  public init(start: Date, daysOff: Int) {
    self.start = start
    self.daysOff = daysOff
  }

  /// The share of normal load planned on `day`, climbing evenly from `startShare` to all of it; nil outside the ramp.
  public func share(on day: Date, calendar: Calendar = .training) -> Double? {
    let offset = calendar.days(from: start, to: calendar.startOfDay(for: day))
    guard offset >= 0, offset < length else { return nil }
    return startShare + (1 - startShare) * Double(offset) / Double(length)
  }

  /// Whether `day` sits in the ramp's first half, when no quality session is planned.
  public func isEasy(_ day: Date, calendar: Calendar = .training) -> Bool {
    let offset = calendar.days(from: start, to: calendar.startOfDay(for: day))
    return offset >= 0 && offset < (length + 1) / 2
  }

  /// The week's load target scaled by the ramp's mean share over its seven days.
  public func scaled(_ target: Double, weekStart: Date, calendar: Calendar = .training) -> Double {
    let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }
    let mean = days.reduce(0) { $0 + (share(on: $1, calendar: calendar) ?? 1) } / 7
    return (target * mean).rounded()
  }

  /// Whether any of the week's days is in the ramp.
  public func covers(weekStart: Date, calendar: Calendar = .training) -> Bool {
    (0..<7).contains { offset in
      calendar.date(byAdding: .day, value: offset, to: weekStart).flatMap { share(on: $0, calendar: calendar) } != nil
    }
  }
}

extension AthleteProfile {
  /// How long ended breaks are kept: past the readiness baselines' 35 days and any return ramp.
  public static let breakMemoryDays = 42

  /// The break covering `date`, if any.
  public func activeBreak(on date: Date, calendar: Calendar = .training) -> PlanBreak? {
    breaks?.last { $0.contains(date, calendar: calendar) }
  }

  /// The ongoing break, if the rider hasn't said they're back.
  public var ongoingBreak: PlanBreak? { breaks?.last(where: \.isOngoing) }

  /// Starts a break today; one already running keeps going under the new reason.
  public mutating func startBreak(_ reason: BreakReason, on date: Date, calendar: Calendar = .training) {
    var all = breaks ?? []
    if let index = all.lastIndex(where: \.isOngoing) {
      all[index].reason = reason
    } else {
      all.append(PlanBreak(reason: reason, start: calendar.startOfDay(for: date)))
    }
    breaks = pruned(all, today: date, calendar: calendar)
  }

  /// Ends the ongoing break today. One started today is dropped: nothing was missed.
  public mutating func endBreak(on date: Date, calendar: Calendar = .training) {
    guard var all = breaks, let index = all.lastIndex(where: \.isOngoing) else { return }
    let today = calendar.startOfDay(for: date)
    if all[index].start >= today { all.remove(at: index) } else { all[index].end = today }
    let kept = pruned(all, today: date, calendar: calendar)
    breaks = kept.isEmpty ? nil : kept
  }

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

  /// The ramp after the most recent break that ended; nil when none did or it was too short to need one.
  public func returnRamp(calendar: Calendar = .training) -> ReturnRamp? {
    guard let last = breaks?.last(where: { !$0.isOngoing }), let end = last.end else { return nil }
    let ramp = ReturnRamp(start: end, daysOff: last.daysOff(today: end, calendar: calendar))
    return ramp.daysOff >= ReturnRamp.minimumDaysOff ? ramp : nil
  }

  private func pruned(_ all: [PlanBreak], today: Date, calendar: Calendar) -> [PlanBreak] {
    guard let cutoff = calendar.date(byAdding: .day, value: -Self.breakMemoryDays, to: calendar.startOfDay(for: today)) else {
      return all
    }
    return all.filter { $0.end.map { $0 >= cutoff } ?? true }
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
