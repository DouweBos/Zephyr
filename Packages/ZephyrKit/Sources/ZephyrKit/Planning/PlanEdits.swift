import Foundation

/// Why the planner refused a rider's (or the assistant's) edit, in a sentence the rider understands.
public enum PlanEditError: LocalizedError, Hashable, Sendable {
  case notPlanned(String)
  case notThisWeek
  case inThePast
  case hardDaysBackToBack(neighbour: String)
  case noTime(minutes: Int, day: Weekday)
  case unknownWorkout

  public var errorDescription: String? {
    switch self {
    case .notPlanned(let name): "\(name) isn't planned any more, so it can't change."
    case .notThisWeek: "A session moves within its own week; the weeks after it are planned afresh."
    case .inThePast: "That day has gone."
    case .hardDaysBackToBack(let neighbour): "\(neighbour) is the day next to it: the plan never puts two hard days back to back."
    case .noTime(let minutes, let day): "There are only \(minutes) min free on \(day.title)s."
    case .unknownWorkout: "There's no workout with that id in the library or your workouts."
    }
  }
}

/// Edits a rider asks for outside the weekly replan: skip a session, move it to another day this week, or put a
/// workout on a day. Each keeps the week planner's own rules (no hard days back to back, the day's time) and records
/// what it changed on the session, so the plan can show and undo it.
public enum PlanEdits {
  /// Skipping keeps the session in the week, marked skipped, so it shows and its load leaves the week's total.
  public static func skip(_ sessionID: String, in week: TrainingWeek, reason: String) throws -> TrainingWeek {
    var week = week
    guard let index = week.sessions.firstIndex(where: { $0.id == sessionID }) else { throw PlanEditError.notThisWeek }
    guard week.sessions[index].status == .planned else { throw PlanEditError.notPlanned(Replanner.name(of: week.sessions[index])) }
    week.sessions[index].status = .skipped
    week.sessions[index].note = reason.isEmpty ? "Skipped" : "Skipped: \(reason)"
    return week
  }

  /// Trades places with whatever is planned on `day`, as a weather move does, recorded so revert puts both back.
  public static func move(
    _ sessionID: String, to day: Date, in week: TrainingWeek, profile: AthleteProfile, today: Date, reason: String,
    calendar: Calendar = .training, now: Date = .now
  ) throws -> TrainingWeek {
    var week = week
    guard let index = week.sessions.firstIndex(where: { $0.id == sessionID }) else { throw PlanEditError.notThisWeek }
    let session = week.sessions[index]
    guard session.status == .planned else { throw PlanEditError.notPlanned(Replanner.name(of: session)) }
    guard week.contains(day, calendar: calendar) else { throw PlanEditError.notThisWeek }
    let target = calendar.startOfDay(for: day)
    guard target >= calendar.startOfDay(for: today) else { throw PlanEditError.inThePast }
    let others = week.sessions.filter { $0.id != sessionID && $0.status != .skipped && $0.status != .missed }
    let displaced = others.filter { calendar.isDate($0.date, inSameDayAs: target) && $0.status == .planned }
    if session.isKey {
      for offset in [-1, 1] {
        guard let neighbourDay = calendar.date(byAdding: .day, value: offset, to: target),
          !calendar.isDate(neighbourDay, inSameDayAs: session.date)
        else { continue }
        if let neighbour = others.first(where: { $0.isKey && calendar.isDate($0.date, inSameDayAs: neighbourDay) }) {
          throw PlanEditError.hardDaysBackToBack(neighbour: Replanner.name(of: neighbour))
        }
      }
    }
    let weekday = Weekday(date: target, calendar: calendar)
    let minutes = profile.minutes(on: weekday)
    guard minutes >= session.durationMinutes else { throw PlanEditError.noTime(minutes: minutes, day: weekday) }
    let group = UUID().uuidString
    func record(_ moved: PlannedSession) -> SessionSwap {
      SessionSwap(
        kind: .move, groupID: group, originalKind: moved.kind, originalDate: moved.date, originalTSS: moved.plannedTSS,
        originalMinutes: moved.durationMinutes, reason: reason, at: now)
    }
    for other in week.sessions.indices where displaced.contains(where: { $0.id == week.sessions[other].id }) {
      week.sessions[other].swap = record(week.sessions[other])
      week.sessions[other].date = calendar.startOfDay(for: session.date)
    }
    week.sessions[index].swap = record(session)
    week.sessions[index].date = target
    week.sessions.sort { $0.date < $1.date }
    return week
  }

  /// Puts `template` on `day`: in place of the day's planned ride (remembered, as a custom swap), or as a new session
  /// on a day without one. Returns the week and the planner's warnings about it.
  public static func schedule(
    _ template: WorkoutTemplate, on day: Date, in week: TrainingWeek, profile: AthleteProfile, today: Date,
    calendar: Calendar = .training, now: Date = .now
  ) throws -> (week: TrainingWeek, sessionID: String, warnings: [CustomSwapPreview.Warning]) {
    guard week.contains(day, calendar: calendar) else { throw PlanEditError.notThisWeek }
    let target = calendar.startOfDay(for: day)
    guard target >= calendar.startOfDay(for: today) else { throw PlanEditError.inThePast }
    if let ride = week.sessions.first(where: { calendar.isDate($0.date, inSameDayAs: target) && $0.status == .planned && $0.kind.isRide }) {
      let preview = CustomSwap.preview(template, for: ride, in: week, profile: profile, calendar: calendar)
      return (CustomSwap.apply(template, to: ride.id, in: week, profile: profile, now: now), ride.id, preview.warnings)
    }
    let variant: RideVariant = profile.hasSmartTrainer ? .indoor : .outdoor
    let session = PlannedSession(
      date: target, kind: .ride(templateID: template.id, variant: variant), plannedTSS: template.tss(for: variant),
      durationMinutes: template.durationMinutes(for: variant), isKey: template.category.isKey, note: "Added by you")
    var week = week
    week.sessions.append(session)
    week.sessions.sort { $0.date < $1.date }
    let preview = CustomSwap.preview(template, for: session, in: week, profile: profile, calendar: calendar)
    return (week, session.id, preview.warnings)
  }
}
