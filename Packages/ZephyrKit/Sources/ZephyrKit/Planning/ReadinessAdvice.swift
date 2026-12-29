import Foundation

/// What readiness suggests for today's plan. Suggestions only: nothing here changes the week until the rider accepts.
public enum ReadinessAdvice {
  /// Moving today's quality session later this week, offered when readiness is low.
  public struct Move: Hashable, Sendable {
    public let session: PlannedSession
    /// The day it would move to; nil when no day this week has room, and today only eases.
    public let day: Date?

    public var message: String {
      let name = Replanner.name(of: session)
      guard let day else { return "Readiness is low today. An easy spin instead of \(name) will do more." }
      return "Readiness is low today. Move \(name) to \(Weekday(date: day).title) and spin easy today?"
    }
  }

  /// A longer easy ride today, offered on a fresh check-in.
  public struct AddedLoad: Hashable, Sendable {
    public let session: PlannedSession
    public let template: WorkoutTemplate
    public let variant: RideVariant

    public var extraMinutes: Int { template.durationMinutes(for: variant) - session.durationMinutes }

    public var message: String {
      "Feeling great and ready: make today's ride \(extraMinutes) minutes longer?"
    }
  }

  /// Low readiness on a quality day: where the session would go if the rider agrees (the tired re-plan does the move).
  public static func move(
    week: TrainingWeek, today: Date, readiness: Readiness.Level?, profile: AthleteProfile, calendar: Calendar = .training
  ) -> Move? {
    guard readiness == .recover else { return nil }
    let todayStart = calendar.startOfDay(for: today)
    guard let session = week.sessions.first(where: {
      $0.status == .planned && $0.isKey && calendar.isDate($0.date, inSameDayAs: todayStart)
    }) else { return nil }
    var trial = week
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
    let moved = Replanner.reschedule(session, in: &trial, after: tomorrow, profile: profile, calendar: calendar)
    return Move(session: session, day: trial.sessions.first { $0.id == moved }?.date)
  }

  /// The most a fresh day lengthens an easy ride: the only trial that raised load on good recovery added about 5% a
  /// block, so this stays a small step.
  public static let addedMinutesCap = 20
  public static let addedShareCap = 0.25

  /// A "Great" check-in on a ready day: today's endurance ride at its next length up, within the day's time. Never in a
  /// recovery week, a return ramp or the day before a quality session.
  public static func addedLoad(
    week: TrainingWeek, today: Date, feeling: Feeling?, readiness: Readiness.Level?, profile: AthleteProfile,
    calendar: Calendar = .training
  ) -> AddedLoad? {
    guard feeling == .great, readiness == .ready, week.phase != .recovery,
          profile.returnRamp(calendar: calendar)?.share(on: today, calendar: calendar) == nil,
          profile.activeBreak(on: today, calendar: calendar) == nil else { return nil }
    let todayStart = calendar.startOfDay(for: today)
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
    guard !week.sessions.contains(where: { $0.isKey && $0.status == .planned && calendar.isDate($0.date, inSameDayAs: tomorrow) }),
          let session = week.sessions.first(where: {
            $0.status == .planned && !$0.isKey && $0.kind.isRide && calendar.isDate($0.date, inSameDayAs: todayStart)
          }),
          let current = WorkoutLibrary.template(id: session.kind.templateID), current.category == .endurance,
          let variant = session.kind.variant else { return nil }
    let others = week.sessions(on: todayStart, calendar: calendar).filter { $0.id != session.id }.reduce(0) { $0 + $1.durationMinutes }
    let room = profile.minutes(on: Weekday(date: todayStart, calendar: calendar)) - others
    let cap = min(addedMinutesCap, Int(Double(session.durationMinutes) * addedShareCap))
    let longer = WorkoutLibrary.lengths(of: current.family)
      .filter {
        let minutes = $0.durationMinutes(for: variant)
        return minutes > session.durationMinutes && minutes - session.durationMinutes <= cap && minutes <= room
      }
      .max { $0.durationMinutes(for: variant) < $1.durationMinutes(for: variant) }
    guard let longer else { return nil }
    return AddedLoad(session: session, template: longer, variant: variant)
  }

  /// The week with the longer ride in, once the rider says yes.
  public static func apply(_ added: AddedLoad, to week: TrainingWeek) -> TrainingWeek {
    var week = week
    guard let index = week.sessions.firstIndex(where: { $0.id == added.session.id }) else { return week }
    week.sessions[index].kind = .ride(templateID: added.template.id, variant: added.variant)
    week.sessions[index].durationMinutes = added.template.durationMinutes(for: added.variant)
    week.sessions[index].plannedTSS = added.template.tss(for: added.variant)
    week.sessions[index].note = "Longer: you felt great"
    return week
  }

  /// Days harder nudges stay paused after a tired check-in or low readiness.
  public static let harderNudgePauseDays = 3

  /// Whether harder nudges are paused on `day`: a tired or awful check-in, or low readiness, on it or the two days before.
  public static func harderNudgesPaused(
    on day: Date, profile: AthleteProfile, lowReadiness: Date?, calendar: Calendar = .training
  ) -> Bool {
    (0..<harderNudgePauseDays).contains { back in
      guard let earlier = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: day)) else { return false }
      let tired = profile.feeling(on: earlier, calendar: calendar).map { $0.rawValue <= Feeling.tired.rawValue } ?? false
      return tired || lowReadiness.map { calendar.isDate($0, inSameDayAs: earlier) } ?? false
    }
  }

  /// Puts the un-nudged pick back for sessions a "how hard" nudge made harder, on today and the next days while paused.
  static func pauseHarderNudges(
    in week: inout TrainingWeek, today: Date, profile: AthleteProfile, lowReadiness: Date?, calendar: Calendar
  ) -> [ReplanChange] {
    let todayStart = calendar.startOfDay(for: today)
    var changes: [ReplanChange] = []
    for index in week.sessions.indices {
      let session = week.sessions[index]
      guard session.nudgedHarder == true, session.status == .planned, session.date >= todayStart,
            harderNudgesPaused(on: session.date, profile: profile, lowReadiness: lowReadiness, calendar: calendar),
            let template = WorkoutLibrary.template(id: session.kind.templateID), let variant = session.kind.variant,
            let calmer = WeekPlanner.pick(template.category, max: session.durationMinutes + 10, desired: session.durationMinutes,
                                          variant: variant, seed: calendar.component(.day, from: session.date), avoid: [])
      else { continue }
      week.sessions[index].kind = .ride(templateID: calmer.id, variant: variant)
      week.sessions[index].durationMinutes = calmer.durationMinutes(for: variant)
      week.sessions[index].plannedTSS = calmer.tss(for: variant)
      week.sessions[index].nudgedHarder = nil
      week.sessions[index].note = harderPausedNote
      changes.append(ReplanChange(sessionID: session.id, message: "Harder \(Replanner.name(of: session)) eased while you recover."))
    }
    return changes
  }

  static let harderPausedNote = "Harder sessions paused for a few days"
}
