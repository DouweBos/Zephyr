import Foundation

/// A one-tap alternative for an outdoor session the weather rules out.
public enum SwapOption: Hashable, Sendable, Identifiable {
  /// The same session on the trainer, in ERG.
  case indoor
  /// A strength session with about the same training load.
  case strength(templateID: String, tss: Double)
  /// Trade places with a drier day later this week.
  case move(to: Date, verdict: WeatherVerdict)

  public var id: String {
    switch self {
    case .indoor: "indoor"
    case .strength(let id, _): "strength-\(id)"
    case .move(let date, _): "move-\(ISO8601.day(date))"
    }
  }

  public var kind: SwapKind {
    switch self {
    case .indoor: .indoor
    case .strength: .strength
    case .move: .move
    }
  }
}

public enum SwapAdvisor {
  /// In the order the card shows them: indoor first when there's a trainer, then strength, then drier days.
  public static func options(
    for session: PlannedSession, in week: TrainingWeek, profile: AthleteProfile,
    forecast: [HourlyForecast], today: Date, calendar: Calendar = .training
  ) -> [SwapOption] {
    guard session.isOutdoorRide, session.status == .planned else { return [] }
    var options: [SwapOption] = []
    if profile.hasSmartTrainer { options.append(.indoor) }
    let phase: StrengthPhase = week.phase == .base ? .foundation : .maintenance
    if let strength = StrengthLibrary.closest(toTSS: session.plannedTSS, preferring: phase) {
      options.append(.strength(templateID: strength.id, tss: strength.estimatedTSS))
    }
    for day in week.days where day > session.date && calendar.startOfDay(for: day) >= calendar.startOfDay(for: today) {
      let minutes = profile.minutes(on: Weekday(date: day, calendar: calendar))
      guard minutes >= session.durationMinutes else { continue }
      let others = week.sessions(on: day, calendar: calendar).filter { $0.status == .planned }
      // Don't stack two hard days or bury a key session.
      if session.isKey, others.contains(where: \.isKey) { continue }
      var probe = session
      probe.date = day
      let verdict = WeatherEvaluator.evaluate(session: probe, forecast: forecast, thresholds: profile.weather)
      if verdict.passes, !verdict.hours.isEmpty {
        options.append(.move(to: day, verdict: verdict))
        break
      }
    }
    return options
  }

  /// Applies a swap, recording on every session it touches what it was before.
  public static func apply(
    _ option: SwapOption, to sessionID: String, in week: TrainingWeek, reason: String, profile: AthleteProfile,
    calendar: Calendar = .training, now: Date = .now
  ) -> TrainingWeek {
    var week = week
    guard let index = week.sessions.firstIndex(where: { $0.id == sessionID }) else { return week }
    let original = week.sessions[index]
    let group = UUID().uuidString
    func record(_ s: PlannedSession, _ kind: SwapKind) -> SessionSwap {
      SessionSwap(
        kind: kind, groupID: group, originalKind: s.kind, originalDate: s.date, originalTSS: s.plannedTSS,
        originalMinutes: s.durationMinutes, reason: reason, at: now)
    }
    switch option {
    case .indoor:
      guard let template = WorkoutLibrary.template(id: original.kind.templateID) else { return week }
      week.sessions[index].swap = record(original, .indoor)
      week.sessions[index].kind = .ride(templateID: template.id, variant: .indoor)
      week.sessions[index].durationMinutes = template.durationMinutes(for: .indoor)
      week.sessions[index].plannedTSS = template.tss(for: .indoor)
    case .strength(let templateID, let tss):
      guard let template = StrengthLibrary.session(id: templateID) else { return week }
      week.sessions[index].swap = record(original, .strength)
      week.sessions[index].kind = .strength(templateID: templateID)
      week.sessions[index].durationMinutes = template.durationMinutes
      week.sessions[index].plannedTSS = tss
      week.sessions[index].isKey = false
    case .move(let date, _):
      for other in week.sessions.indices where calendar.isDate(week.sessions[other].date, inSameDayAs: date)
        && week.sessions[other].status == .planned {
        let moved = week.sessions[other]
        week.sessions[other].swap = record(moved, .move)
        week.sessions[other].date = original.date
        // The session moving into the bad day goes indoors if it can.
        if moved.isOutdoorRide, profile.hasSmartTrainer, let template = WorkoutLibrary.template(id: moved.kind.templateID) {
          week.sessions[other].kind = .ride(templateID: template.id, variant: .indoor)
          week.sessions[other].durationMinutes = template.durationMinutes(for: .indoor)
          week.sessions[other].plannedTSS = template.tss(for: .indoor)
        }
      }
      week.sessions[index].swap = record(original, .move)
      week.sessions[index].date = calendar.startOfDay(for: date)
    }
    return week
  }

  /// Undoes the swap `sessionID` took part in, restoring every session in the same swap.
  public static func revert(_ sessionID: String, in week: TrainingWeek) -> TrainingWeek {
    var week = week
    guard let group = week.sessions.first(where: { $0.id == sessionID })?.swap?.groupID else { return week }
    for index in week.sessions.indices where week.sessions[index].swap?.groupID == group {
      guard let swap = week.sessions[index].swap else { continue }
      week.sessions[index].kind = swap.originalKind
      week.sessions[index].date = swap.originalDate
      week.sessions[index].plannedTSS = swap.originalTSS
      week.sessions[index].durationMinutes = swap.originalMinutes
      if case .ride(let id, _) = swap.originalKind {
        week.sessions[index].isKey = WorkoutLibrary.template(id: id)?.category.isKey ?? false
      } else {
        week.sessions[index].isKey = false
      }
      week.sessions[index].swap = nil
    }
    return week
  }
}
