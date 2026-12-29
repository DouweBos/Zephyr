import Foundation

/// A kind of training the rider can ask for more or less of.
public enum NudgeFocus: String, Codable, CaseIterable, Sendable, Identifiable, CodingKeyRepresentable {
  case endurance, threshold, vo2max, anaerobic, strength

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .endurance: "Endurance volume"
    case .threshold: "Threshold and sweet spot"
    case .vo2max: "VO2max"
    case .anaerobic: "Anaerobic and sprints"
    case .strength: "Strength"
    }
  }

  public var summary: String {
    switch self {
    case .endurance: "Longer long rides and shorter intervals, at the same weekly load."
    case .threshold: "Sustained efforts just under and at your FTP."
    case .vo2max: "Hard efforts of a few minutes."
    case .anaerobic: "Short maximal efforts and sprints."
    case .strength: "Strength sessions off the bike."
    }
  }

  public var symbol: String {
    switch self {
    case .endurance: "road.lanes"
    case .threshold: "gauge.with.dots.needle.67percent"
    case .vo2max: "heart.circle"
    case .anaerobic: "bolt"
    case .strength: "dumbbell"
    }
  }

  /// The title mid-sentence: lowercase, VO2max kept as written.
  public var phrase: String { Self.phrase(title) }

  public static func phrase(_ text: String) -> String {
    text.lowercased().replacingOccurrences(of: "vo2max", with: "VO2max")
  }

  /// The quality-session categories this focus weighs.
  public var categories: [WorkoutCategory] {
    switch self {
    case .threshold: [.sweetSpot, .threshold]
    case .vo2max: [.vo2max]
    case .anaerobic: [.anaerobic, .sprint]
    case .endurance, .strength: []
    }
  }

  /// Strength can only go up one: two sessions a week in base is already the most the planner fits.
  public var amountRange: ClosedRange<Int> { self == .strength ? -2...1 : -2...2 }

  /// Whether the rider can ask for harder or easier sessions of this kind.
  public var hasIntensity: Bool { !categories.isEmpty }

  public static func focus(of category: WorkoutCategory) -> NudgeFocus? {
    allCases.first { $0.categories.contains(category) }
  }

  public func amountLabel(_ step: Int) -> String {
    switch step {
    case ...(-2): self == .strength ? "None" : "Much less"
    case -1: "Less"
    case 0: "As planned"
    case 1: "More"
    default: "Much more"
    }
  }

  public static func intensityLabel(_ step: Int) -> String {
    switch step {
    case ...(-2): "Much easier"
    case -1: "Easier"
    case 0: "As planned"
    case 1: "Harder"
    default: "Much harder"
    }
  }
}

/// One focus's nudge: how much more or less of it, how much harder or easier, and until when.
public struct ZoneNudge: Codable, Hashable, Sendable {
  public var amount: Int
  public var intensity: Int
  /// Weeks starting on or after this day plan without it; nil keeps it until the rider changes it.
  public var until: Date?

  public init(amount: Int = 0, intensity: Int = 0, until: Date? = nil) {
    self.amount = amount
    self.intensity = intensity
    self.until = until
  }

  public var isNeutral: Bool { amount == 0 && intensity == 0 }
}

/// The rider's bias on their plan, by focus. Kept in the profile so it syncs; the planner applies it within its safety
/// rules and records where a rule won.
public struct TrainingBias: Codable, Hashable, Sendable {
  public var nudges: [NudgeFocus: ZoneNudge]

  public init(nudges: [NudgeFocus: ZoneNudge] = [:]) {
    self.nudges = nudges.filter { !$0.value.isNeutral }
  }

  public static let none = TrainingBias()
  /// Steps either way: ±1 is about half again or half as much, ±2 double or none.
  public static let range = -2...2

  public func amount(_ focus: NudgeFocus) -> Int { nudges[focus]?.amount ?? 0 }
  public func intensity(_ focus: NudgeFocus) -> Int { focus.hasIntensity ? nudges[focus]?.intensity ?? 0 : 0 }
  public var isNeutral: Bool { nudges.values.allSatisfy(\.isNeutral) }

  public mutating func setAmount(_ step: Int, for focus: NudgeFocus) {
    update(focus) { $0.amount = min(max(step, focus.amountRange.lowerBound), focus.amountRange.upperBound) }
  }

  public mutating func setIntensity(_ step: Int, for focus: NudgeFocus) {
    guard focus.hasIntensity else { return }
    update(focus) { $0.intensity = min(max(step, Self.range.lowerBound), Self.range.upperBound) }
  }

  /// Gives every nudge the same end: a date, or nil for until changed.
  public mutating func setUntil(_ date: Date?) {
    for focus in nudges.keys { nudges[focus]?.until = date }
  }

  private mutating func update(_ focus: NudgeFocus, _ change: (inout ZoneNudge) -> Void) {
    var nudge = nudges[focus] ?? ZoneNudge(until: nudges.values.first?.until)
    change(&nudge)
    nudges[focus] = nudge.isNeutral ? nil : nudge
  }

  /// The bias with "Train my limiter" folded in: one step more of the limiter's focus, unless the rider set how much of
  /// that focus themselves. It then goes through the planner like any nudge, rules and notes included.
  public func leaning(on limiter: NudgeFocus?) -> TrainingBias {
    guard let limiter, limiter.hasIntensity, amount(limiter) == 0 else { return self }
    var bias = self
    var nudge = nudges[limiter] ?? ZoneNudge()
    nudge.amount = 1
    nudge.until = nil
    bias.nudges[limiter] = nudge
    return bias
  }

  /// The nudges in one line, in plain words: "More threshold and sweet spot, harder VO2max"; nil with none.
  public var summary: String? {
    let parts = NudgeFocus.allCases.flatMap { focus -> [String] in
      let amount = amount(focus), hard = intensity(focus)
      var words: [String] = []
      let much = focus == .strength && amount <= -2 ? "no" : focus.amountLabel(amount).lowercased()
      if amount != 0 { words.append("\(much) \(focus.phrase)") }
      if hard != 0 { words.append("\(NudgeFocus.intensityLabel(hard).lowercased()) \(focus.phrase)") }
      return words
    }
    guard let first = parts.first else { return nil }
    let line = parts.joined(separator: ", ")
    return first.prefix(1).uppercased() + line.dropFirst()
  }

  /// The nudges a week starting on `weekStart` plans with: expired ones drop out.
  public func active(on weekStart: Date) -> TrainingBias {
    TrainingBias(nudges: nudges.filter { $0.value.until.map { weekStart < $0 } ?? true })
  }

  /// The first day after the four-week block `today` is in: "for this block" ends there.
  public static func blockEnd(anchor: Date, today: Date, calendar: Calendar = .training) -> Date {
    let weeks = max(0, calendar.days(from: calendar.startOfWeek(for: anchor), to: today) / 7)
    let blocks = weeks / Periodization.cycleLength + 1
    return calendar.date(byAdding: .day, value: blocks * Periodization.cycleLength * 7, to: calendar.startOfWeek(for: anchor))
      ?? today
  }
}
