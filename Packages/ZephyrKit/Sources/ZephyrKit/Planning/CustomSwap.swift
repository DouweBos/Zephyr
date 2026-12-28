import Foundation

/// Swapping a planned session for one of the rider's own workouts: what changes in load and zones, and which of the
/// planner's own rules the swap would break.
public struct CustomSwapPreview: Hashable, Sendable {
  public struct Side: Hashable, Sendable {
    public let name: String
    public let tss: Double
    public let minutes: Int
    public let isKey: Bool
    /// Seconds in each power zone, Z1 to Z7; all zero for strength.
    public let zoneSeconds: [Int]
  }

  public enum Warning: Hashable, Sendable {
    /// A hard session the day before or after another one.
    case hardDaysBackToBack(neighbour: String, before: Bool)
    /// Strength the day before a hard session.
    case strengthDayBefore
    /// More quality than a recovery week holds.
    case recoveryWeek
    /// Longer than the day's available time.
    case longerThanDay(minutes: Int, day: Weekday)
    /// Hard enough against the plan that the replan will ease tomorrow.
    case tomorrowEases

    public var message: String {
      switch self {
      case .hardDaysBackToBack(let neighbour, let before):
        "\(neighbour) is the day \(before ? "before" : "after"): the plan never puts two hard days back to back."
      case .strengthDayBefore:
        "Strength is the day before: its fatigue carries into a hard session."
      case .recoveryWeek:
        "This is a recovery week: it keeps one short quality session (up to \(CustomSwap.recoveryWeekMinutes) min) so the work sinks in."
      case .longerThanDay(let minutes, let day):
        "Longer than the \(minutes) min you have on \(day.title)s."
      case .tomorrowEases:
        "Much harder than planned: tomorrow's ride will ease after it, as after any hard ride."
      }
    }
  }

  public let planned: Side
  public let replacement: Side
  public let weekTSSBefore: Double
  public let weekTSSAfter: Double
  public let weekTarget: Double
  public let warnings: [Warning]

  public var tssDelta: Double { replacement.tss - planned.tss }
  public var minutesDelta: Int { replacement.minutes - planned.minutes }
  public var zoneDeltaSeconds: [Int] { zip(replacement.zoneSeconds, planned.zoneSeconds).map { $0 - $1 } }
}

public enum CustomSwap {
  /// The longest quality session a recovery week holds (the week planner's recovery-week cap).
  public static let recoveryWeekMinutes = 50

  /// The variant the custom workout rides in: a ride keeps its own, strength goes indoors when there's a trainer.
  static func variant(for session: PlannedSession, profile: AthleteProfile) -> RideVariant {
    session.kind.variant ?? (profile.hasSmartTrainer ? .indoor : .outdoor)
  }

  public static func preview(
    _ template: WorkoutTemplate, for session: PlannedSession, in week: TrainingWeek, profile: AthleteProfile,
    calendar: Calendar = .training
  ) -> CustomSwapPreview {
    let variant = variant(for: session, profile: profile)
    let plannedTemplate = WorkoutLibrary.template(id: session.kind.templateID)
    let planned = CustomSwapPreview.Side(
      name: Replanner.name(of: session), tss: session.plannedTSS, minutes: session.durationMinutes, isKey: session.isKey,
      zoneSeconds: session.kind.isRide ? plannedTemplate?.zoneSeconds(for: session.kind.variant ?? .outdoor) ?? zeros : zeros)
    let replacement = CustomSwapPreview.Side(
      name: template.name, tss: template.tss(for: variant), minutes: template.durationMinutes(for: variant),
      isKey: template.category.isKey, zoneSeconds: template.zoneSeconds(for: variant))
    return CustomSwapPreview(
      planned: planned, replacement: replacement, weekTSSBefore: week.plannedTSS,
      weekTSSAfter: week.plannedTSS - (session.status == .skipped ? 0 : session.plannedTSS) + replacement.tss,
      weekTarget: week.targetTSS,
      warnings: warnings(replacement, template: template, session: session, week: week, profile: profile, calendar: calendar))
  }

  private static let zeros = Array(repeating: 0, count: PowerZones.all.count)

  /// The week planner's and replanner's own rules, asked of the swapped week.
  static func warnings(
    _ new: CustomSwapPreview.Side, template: WorkoutTemplate, session: PlannedSession, week: TrainingWeek,
    profile: AthleteProfile, calendar: Calendar
  ) -> [CustomSwapPreview.Warning] {
    var warnings: [CustomSwapPreview.Warning] = []
    let others = week.sessions.filter { $0.id != session.id && $0.status != .skipped && $0.status != .missed }
    func on(_ offset: Int) -> [PlannedSession] {
      guard let day = calendar.date(byAdding: .day, value: offset, to: session.date) else { return [] }
      return others.filter { calendar.isDate($0.date, inSameDayAs: day) }
    }
    if new.isKey {
      for (offset, before) in [(-1, true), (1, false)] {
        if let neighbour = on(offset).first(where: \.isKey) {
          warnings.append(.hardDaysBackToBack(neighbour: Replanner.name(of: neighbour), before: before))
        }
      }
      if on(-1).contains(where: \.kind.isStrength) { warnings.append(.strengthDayBefore) }
      if week.phase == .recovery, new.minutes > recoveryWeekMinutes || others.contains(where: \.isKey) {
        warnings.append(.recoveryWeek)
      }
    }
    let day = Weekday(date: session.date, calendar: calendar)
    let room = profile.minutes(on: day) - on(0).filter { $0.status == .planned }.reduce(0) { $0 + $1.durationMinutes }
    if new.minutes > room { warnings.append(.longerThanDay(minutes: max(0, room), day: day)) }
    // The replan's overdone rule, read ahead: a much harder session that needs recovery eases a planned ride tomorrow.
    let intensity = template.intensityFactor(for: variant(for: session, profile: profile))
    let needsRecovery = new.tss >= 100 || (intensity >= 0.85 && new.tss >= 30)
    if new.tss >= session.plannedTSS * Replanner.overdoneShare, needsRecovery,
       on(1).contains(where: { $0.kind.isRide && $0.status == .planned }) {
      warnings.append(.tomorrowEases)
    }
    return warnings
  }

  /// Puts the custom workout in the session's place, remembering what it was so one tap puts it back. A session
  /// already swapped (indoors, say) keeps its first original.
  public static func apply(
    _ template: WorkoutTemplate, to sessionID: String, in week: TrainingWeek, profile: AthleteProfile, now: Date = .now
  ) -> TrainingWeek {
    var week = week
    guard let index = week.sessions.firstIndex(where: { $0.id == sessionID }) else { return week }
    let session = week.sessions[index]
    let variant = variant(for: session, profile: profile)
    let earlier = session.swap.flatMap { $0.kind == .move ? nil : $0 }
    week.sessions[index].swap = SessionSwap(
      kind: .custom, groupID: UUID().uuidString, originalKind: earlier?.originalKind ?? session.kind,
      originalDate: session.date, originalTSS: earlier?.originalTSS ?? session.plannedTSS,
      originalMinutes: earlier?.originalMinutes ?? session.durationMinutes, reason: template.name, at: now)
    week.sessions[index].kind = .ride(templateID: template.id, variant: variant)
    week.sessions[index].durationMinutes = template.durationMinutes(for: variant)
    week.sessions[index].plannedTSS = template.tss(for: variant)
    week.sessions[index].isKey = template.category.isKey
    return week
  }
}

extension WorkoutTemplate {
  /// Seconds in each power zone, Z1 to Z7, as a perfect execution would ride them; ramps are read every 10 s.
  public func zoneSeconds(for variant: RideVariant = .indoor) -> [Int] {
    var seconds = Array(repeating: 0, count: PowerZones.all.count)
    for step in steps(for: variant) {
      guard step.isRamp else {
        seconds[PowerZones.zone(forFraction: step.allOut ? 2.0 : step.target).index - 1] += step.durationSec
        continue
      }
      var t = 0
      while t < step.durationSec {
        let dt = min(10, step.durationSec - t)
        let fraction = step.powerLow + (step.powerHigh - step.powerLow) * (Double(t) + Double(dt) / 2) / Double(step.durationSec)
        seconds[PowerZones.zone(forFraction: fraction).index - 1] += dt
        t += dt
      }
    }
    return seconds
  }
}
