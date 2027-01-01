import Foundation

public enum TrainingPhase: String, Codable, CaseIterable, Sendable {
  case base, build, recovery

  public var title: String {
    switch self {
    case .base: "Base"
    case .build: "Build"
    case .recovery: "Recovery"
    }
  }

  public var summary: String { summary(withStrength: true) }

  /// The week in a line; a rider opted out of strength hears nothing of it.
  public func summary(withStrength strength: Bool) -> String {
    switch self {
    case .base: strength ? "Mostly endurance, one quality session and foundation strength." : "Mostly endurance and one quality session."
    case .build: strength ? "Two quality sessions, strength on maintenance." : "Two quality sessions."
    case .recovery: "Lighter week so the work sinks in."
    }
  }
}

public enum SessionKind: Codable, Hashable, Sendable {
  case ride(templateID: String, variant: RideVariant)
  case strength(templateID: String)

  public var isRide: Bool {
    if case .ride = self { return true }
    return false
  }

  public var isStrength: Bool { !isRide }

  public var templateID: String {
    switch self {
    case .ride(let id, _), .strength(let id): id
    }
  }

  public var variant: RideVariant? {
    if case .ride(_, let variant) = self { return variant }
    return nil
  }
}

public enum SessionStatus: String, Codable, Sendable {
  case planned, completed, missed, skipped
}

public enum SwapKind: String, Codable, Sendable {
  case indoor, strength, move, custom

  public var title: String {
    switch self {
    case .indoor: "Ride indoors"
    case .strength: "Strength instead"
    case .move: "Move to a drier day"
    case .custom: "Your own workout"
    }
  }
}

/// What a session was before a swap, so one tap puts it back.
public struct SessionSwap: Codable, Hashable, Sendable {
  public var kind: SwapKind
  public var groupID: String
  public var originalKind: SessionKind
  public var originalDate: Date
  public var originalTSS: Double
  public var originalMinutes: Int
  public var reason: String
  public var at: Date

  public init(
    kind: SwapKind, groupID: String, originalKind: SessionKind, originalDate: Date, originalTSS: Double,
    originalMinutes: Int, reason: String, at: Date = .now
  ) {
    self.kind = kind
    self.groupID = groupID
    self.originalKind = originalKind
    self.originalDate = originalDate
    self.originalTSS = originalTSS
    self.originalMinutes = originalMinutes
    self.reason = reason
    self.at = at
  }
}

public struct PlannedSession: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  /// Start of the day it's planned on.
  public var date: Date
  public var kind: SessionKind
  public var plannedTSS: Double
  public var durationMinutes: Int
  public var status: SessionStatus
  /// A hard day: the planner keeps these apart.
  public var isKey: Bool
  public var activityID: String?
  public var swap: SessionSwap?
  /// Why the planner put or moved it here, shown on the session.
  public var note: String?
  /// Picked harder than the category's middle by a "how hard" nudge; a tired day pauses these.
  public var nudgedHarder: Bool?

  public init(
    id: String = UUID().uuidString, date: Date, kind: SessionKind, plannedTSS: Double, durationMinutes: Int,
    status: SessionStatus = .planned, isKey: Bool, activityID: String? = nil, swap: SessionSwap? = nil, note: String? = nil
  ) {
    self.id = id
    self.date = date
    self.kind = kind
    self.plannedTSS = plannedTSS
    self.durationMinutes = durationMinutes
    self.status = status
    self.isKey = isKey
    self.activityID = activityID
    self.swap = swap
    self.note = note
  }

  public var isOutdoorRide: Bool { kind.variant == .outdoor }
}

public struct TrainingWeek: Codable, Hashable, Sendable, Identifiable {
  public var start: Date
  public var phase: TrainingPhase
  /// 1-based, counting from the rider's first week with Zephyr.
  public var cycle: Int
  public var weekInCycle: Int
  public var targetTSS: Double
  public var sessions: [PlannedSession]
  /// Where a safety rule limited the rider's nudges this week, in their words.
  public var nudgeNotes: [String]?

  public var id: String { ISO8601.day(start) }

  public init(start: Date, phase: TrainingPhase, cycle: Int, weekInCycle: Int, targetTSS: Double, sessions: [PlannedSession]) {
    self.start = start
    self.phase = phase
    self.cycle = cycle
    self.weekInCycle = weekInCycle
    self.targetTSS = targetTSS
    self.sessions = sessions
  }

  public var plannedTSS: Double { sessions.filter { $0.status != .skipped }.reduce(0) { $0 + $1.plannedTSS } }
  public var plannedMinutes: Int { sessions.filter { $0.status != .skipped }.reduce(0) { $0 + $1.durationMinutes } }

  public func sessions(on date: Date, calendar: Calendar = .training) -> [PlannedSession] {
    sessions.filter { calendar.isDate($0.date, inSameDayAs: date) }
  }

  public func contains(_ date: Date, calendar: Calendar = .training) -> Bool {
    let days = calendar.days(from: start, to: date)
    return days >= 0 && days < 7
  }

  public var days: [Date] {
    (0..<7).compactMap { Calendar.training.date(byAdding: .day, value: $0, to: start) }
  }
}

/// The rolling plan: the current week and the next ones. It never ends; each re-plan extends it.
public struct TrainingPlan: Codable, Hashable, Sendable, Identifiable {
  /// Weeks in a cycle: base and build, then a recovery week (spec/engine/periodization.md).
  public static let cycleLength = 4

  public var id: String
  /// The Monday of the rider's first week, which numbers the cycles.
  public var anchor: Date
  public var weeks: [TrainingWeek]
  public var updatedAt: Date

  public init(id: String = "plan", anchor: Date, weeks: [TrainingWeek], updatedAt: Date = .now) {
    self.id = id
    self.anchor = anchor
    self.weeks = weeks
    self.updatedAt = updatedAt
  }

  public func week(containing date: Date) -> TrainingWeek? {
    weeks.first { $0.contains(date) }
  }

  public func session(id: String) -> PlannedSession? {
    weeks.lazy.flatMap(\.sessions).first { $0.id == id }
  }

  public mutating func update(_ week: TrainingWeek) {
    if let index = weeks.firstIndex(where: { $0.id == week.id }) {
      weeks[index] = week
    } else {
      weeks.append(week)
      weeks.sort { $0.start < $1.start }
    }
  }
}
