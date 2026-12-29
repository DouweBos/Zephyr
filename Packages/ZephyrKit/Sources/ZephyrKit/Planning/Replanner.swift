import Foundation

/// One thing the re-plan changed, explained for the rider.
public struct ReplanChange: Hashable, Sendable {
  public let sessionID: String?
  public let message: String
}

/// Reshuffles the rest of the week after missed, extra or tired days. Completed sessions are never touched.
public enum Replanner {
  public static func replan(
    week: TrainingWeek, activities: [Activity], today: Date, profile: AthleteProfile, tired: Bool = false,
    readiness: Readiness.Level? = nil, calendar: Calendar = .training
  ) -> (TrainingWeek, [ReplanChange]) {
    var week = week
    var changes: [ReplanChange] = []
    let todayStart = calendar.startOfDay(for: today)
    let inWeek = activities.filter { week.contains($0.startDate, calendar: calendar) }

    // Match each activity to at most one planned session: the one it was ridden for (any day this week), else one
    // that day; rides to rides, strength to strength.
    let (matched, unmatched) = match(inWeek, to: &week, calendar: calendar)

    if let paused = pauseForBreaks(&week, profile: profile, calendar: calendar) { changes.append(paused) }

    // Anything planned before today that didn't happen is missed.
    for index in week.sessions.indices where week.sessions[index].status == .planned && week.sessions[index].date < todayStart {
      week.sessions[index].status = .missed
    }

    // A planned ride far off its plan: ridden much harder it takes tomorrow's load like an extra ride; a quality session
    // cut well short is ridden again later in the week if there's room.
    var overdone: [Activity] = []
    var freeRides: [Activity] = []
    for (activity, session) in matched where session.kind.isRide && activity.strength == nil {
      let verdict = verdict(activity, for: session)
      // The free riding round a workout is an unplanned ride of its own: long or hard enough, it eases tomorrow too.
      if verdict != .overdone, let free = freePart(of: activity, for: session), needsRecovery(free) {
        freeRides.append(free)
      }
      if verdict == .overdone {
        overdone.append(activity)
      } else if verdict == .cutShort, session.note?.hasPrefix(cutShortNote) != true,
                let moved = reschedule(session, in: &week, after: calendar.startOfDay(for: activity.startDate), profile: profile,
                                       calendar: calendar) {
        if let index = week.sessions.firstIndex(where: { $0.id == session.id }) { week.sessions[index].note = cutShortNote }
        changes.append(ReplanChange(sessionID: moved, message: "\(name(of: session)) was cut short, so it's on again later this week."))
      }
    }

    // A hard or very long unplanned ride takes tomorrow's load: tomorrow becomes easy. Easy riding recovers overnight.
    let heavy = unmatched.filter(needsRecovery).map { ($0, "extra ride") } + overdone.map { ($0, "hard ride") }
      + freeRides.map { ($0, "long ride") }
    for (extra, what) in heavy {
      let day = calendar.startOfDay(for: extra.startDate)
      guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: day), tomorrow >= todayStart else { continue }
      for index in week.sessions.indices where calendar.isDate(week.sessions[index].date, inSameDayAs: tomorrow)
        && week.sessions[index].status == .planned && week.sessions[index].kind.isRide {
        let session = week.sessions[index]
        if session.isKey, let moved = reschedule(session, in: &week, after: tomorrow, profile: profile, calendar: calendar) {
          changes.append(ReplanChange(sessionID: moved, message: "Moved \(name(of: session)) after your \(what)."))
        }
        makeEasy(&week.sessions[index], note: "Easier after your \(what)")
        changes.append(ReplanChange(sessionID: session.id, message: "Tomorrow is easier after your \(what)."))
      }
    }

    // A missed quality session moves to the next free day if there is one.
    for session in week.sessions where session.status == .missed && session.isKey && session.note?.hasPrefix("Rescheduled") != true {
      guard let newID = reschedule(session, in: &week, after: todayStart.addingTimeInterval(-1), profile: profile, calendar: calendar)
      else { continue }
      if let index = week.sessions.firstIndex(where: { $0.id == session.id }) {
        week.sessions[index].note = "Rescheduled"
      }
      changes.append(ReplanChange(sessionID: newID, message: "Moved missed \(name(of: session)) to later this week."))
    }

    // Tired: today's hard session becomes easy and moves later if it can.
    if tired, let index = week.sessions.firstIndex(where: {
      $0.status == .planned && $0.isKey && calendar.isDate($0.date, inSameDayAs: todayStart)
    }) {
      let session = week.sessions[index]
      let moved = reschedule(session, in: &week, after: calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart,
                             profile: profile, calendar: calendar)
      if let target = week.sessions.firstIndex(where: { $0.id == session.id }) {
        makeEasy(&week.sessions[target], note: "Taking it easy today")
      }
      changes.append(ReplanChange(
        sessionID: session.id,
        message: moved == nil ? "Today is an easy spin instead." : "Today is easy; \(name(of: session)) moved later this week."))
    }

    // A tired check-in or low readiness pauses harder nudges for a few days.
    changes += ReadinessAdvice.pauseHarderNudges(
      in: &week, today: today, profile: profile, lowReadiness: readiness == .recover ? today : nil, calendar: calendar)
    return (week, changes)
  }

  static func match(
    _ activities: [Activity], to week: inout TrainingWeek, calendar: Calendar
  ) -> (matched: [(activity: Activity, session: PlannedSession)], unmatched: [Activity]) {
    var unmatched: [Activity] = []
    var matched: [(activity: Activity, session: PlannedSession)] = []
    for activity in activities.sorted(by: { $0.startDate < $1.startDate }) {
      let open = week.sessions.indices.filter { index in
        let s = week.sessions[index]
        return s.activityID == nil && s.status != .completed && (activity.sport == .strength ? s.kind.isStrength : s.kind.isRide)
      }
      let planned = open.first { week.sessions[$0].id == activity.plannedSessionID }
      if let index = planned ?? open.first(where: { calendar.isDate(week.sessions[$0].date, inSameDayAs: activity.startDate) }) {
        week.sessions[index].status = .completed
        week.sessions[index].activityID = activity.id
        if let event = activity.eventResult { week.sessions[index].note = "Ridden as \(event.name)" }
        matched.append((activity, week.sessions[index]))
      } else if let session = week.sessions.first(where: { $0.activityID == activity.id }) {
        matched.append((activity, session))
      } else {
        unmatched.append(activity)
      }
    }
    return (matched, unmatched)
  }

  /// A break pauses the plan: its days' sessions are skipped, not missed, and an ongoing one pauses the rest of the week.
  static func pauseForBreaks(_ week: inout TrainingWeek, profile: AthleteProfile, calendar: Calendar) -> ReplanChange? {
    var pausedFor: BreakReason?
    for index in week.sessions.indices where week.sessions[index].status == .planned {
      guard let spell = profile.activeBreak(on: week.sessions[index].date, calendar: calendar) else { continue }
      week.sessions[index].status = .skipped
      week.sessions[index].note = pausedNote(spell.reason)
      pausedFor = spell.reason
    }
    return pausedFor.map { ReplanChange(sessionID: nil, message: "Your plan is paused while you're \($0.phrase).") }
  }

  /// Puts a copy of `session` on the first day after `after` that has room and no hard day either side; it
  /// replaces an easy ride there. Returns the new session's id.
  @discardableResult
  static func reschedule(
    _ session: PlannedSession, in week: inout TrainingWeek, after: Date, profile: AthleteProfile, calendar: Calendar
  ) -> String? {
    for day in week.days where day > after {
      let minutes = profile.minutes(on: Weekday(date: day, calendar: calendar))
      guard minutes >= session.durationMinutes, profile.activeBreak(on: day, calendar: calendar) == nil else { continue }
      let neighbours = [-1, 0, 1].compactMap { calendar.date(byAdding: .day, value: $0, to: day) }
      let clash = week.sessions.contains { other in
        other.id != session.id && other.isKey && other.status != .skipped && other.status != .missed
          && neighbours.contains { calendar.isDate(other.date, inSameDayAs: $0) }
      }
      guard !clash else { continue }
      for index in week.sessions.indices where calendar.isDate(week.sessions[index].date, inSameDayAs: day)
        && week.sessions[index].status == .planned && week.sessions[index].kind.isRide {
        week.sessions[index].status = .skipped
        week.sessions[index].note = "Made room for \(name(of: session))"
      }
      var copy = session
      copy.id = UUID().uuidString
      copy.date = calendar.startOfDay(for: day)
      copy.status = .planned
      copy.activityID = nil
      copy.note = "Moved from \(Weekday(date: session.date, calendar: calendar).title)"
      week.sessions.append(copy)
      week.sessions.sort { $0.date < $1.date }
      return copy.id
    }
    return nil
  }

  /// How a ride did against the session it completed, as the week answers it.
  public enum Verdict: Hashable, Sendable {
    /// Within the bounds: nothing else changes.
    case asPlanned
    /// Ridden much harder and needing recovery: tomorrow eases.
    case overdone
    /// A quality session at under half its load: ridden again later in the week.
    case cutShort
  }

  /// The verdict the replan acts on. A workout started or dropped mid-ride is judged on its own part, not the free
  /// riding round it.
  public static func verdict(_ activity: Activity, for session: PlannedSession) -> Verdict {
    let tss = activity.sessionTSS ?? activity.tss ?? 0
    if tss >= overdoneReference(session) * overdoneShare, needsRecovery(activity) { return .overdone }
    // A race on an easy day is overdone whatever its load: it's high-intensity work the day was meant to recover from.
    if activity.eventResult?.kind == .race, !session.isKey, needsRecovery(activity) { return .overdone }
    if session.isKey, tss < session.plannedTSS * cutShortShare { return .cutShort }
    return .asPlanned
  }

  /// The free riding before or after the workout in a ride that was more than it, as an unplanned ride: the load
  /// beyond the workout's part over the time beyond the session's length.
  static func freePart(of activity: Activity, for session: PlannedSession) -> Activity? {
    guard let part = activity.sessionTSS, let total = activity.tss, total > part else { return nil }
    let seconds = (activity.movingSec ?? activity.durationSec) - session.durationMinutes * 60
    guard seconds > 0 else { return nil }
    var free = activity
    free.tss = total - part
    free.sessionTSS = nil
    free.durationSec = seconds
    free.movingSec = nil
    return free
  }

  /// The load "much harder" is judged against: a custom workout swapped in is judged against the lighter of it and the
  /// session the week was planned around, so swapping in a harder workout eases tomorrow like any hard ride.
  static func overdoneReference(_ session: PlannedSession) -> Double {
    guard let swap = session.swap, swap.kind == .custom else { return session.plannedTSS }
    return min(session.plannedTSS, swap.originalTSS)
  }

  /// A planned ride at this share of its planned load or more, hard or long enough to need recovery, eases tomorrow.
  public static let overdoneShare = 1.5
  /// A quality session ridden at under this share of its planned load is ridden again later in the week.
  public static let cutShortShare = 0.5
  static let cutShortNote = "Cut short"

  static func pausedNote(_ reason: BreakReason) -> String { "Paused while you're \(reason.phrase)" }

  /// Threshold work and above needs 24–48 h; easy riding is back within a day unless it was a very long one.
  static func needsRecovery(_ activity: Activity) -> Bool {
    guard activity.strength == nil, let tss = activity.tss, tss > 0 else { return false }
    let hours = Double(activity.movingSec ?? activity.durationSec) / 3600
    let intensity = hours > 0 ? (tss / hours / 100).squareRoot() : 0
    return tss >= 100 || (intensity >= 0.85 && tss >= 30)
  }

  static func makeEasy(_ session: inout PlannedSession, note: String) {
    let minutes = max(30, min(session.durationMinutes, 60))
    let template = WorkoutLibrary.lengths(of: "rec")
      .min { abs($0.durationMinutes() - minutes) < abs($1.durationMinutes() - minutes) }
    guard let template else { return }
    let variant = session.kind.variant ?? .outdoor
    session.kind = .ride(templateID: template.id, variant: variant)
    session.durationMinutes = template.durationMinutes(for: variant)
    session.plannedTSS = template.tss(for: variant)
    session.isKey = false
    session.note = note
  }

  public static func name(of session: PlannedSession) -> String {
    switch session.kind {
    case .ride(let id, _): WorkoutLibrary.template(id: id)?.name ?? "the session"
    case .strength(let id): StrengthLibrary.session(id: id)?.name ?? "strength"
    }
  }
}

/// Keeps the rolling plan a few weeks ahead. Future weeks are rewritten freely; the current one only by the replanner.
public enum PlanGenerator {
  /// Weeks planned after the current one.
  public static let weeksAhead = 3

  public static func extend(
    _ plan: TrainingPlan?, profile: AthleteProfile, fitness: Double, today: Date, regenerateFuture: Bool = false,
    calendar: Calendar = .training
  ) -> TrainingPlan {
    let currentStart = calendar.startOfWeek(for: today)
    var plan = plan ?? TrainingPlan(anchor: currentStart, weeks: [])
    // Without a catalog there's nothing to plan with; weeks fill in once it arrives.
    guard WorkoutLibrary.isLoaded else { return plan }
    var projected = fitness
    for offset in 0...weeksAhead {
      guard let start = calendar.date(byAdding: .day, value: 7 * offset, to: currentStart) else { continue }
      let position = Periodization.position(of: start, anchor: plan.anchor, calendar: calendar)
      let target = Periodization.targetTSS(position: position, fitness: projected, profile: profile)
      let exists = plan.weeks.contains { $0.id == ISO8601.day(start, calendar: calendar) }
      if !exists || (regenerateFuture && offset > 0) {
        let recent = recentTemplates(before: start, in: plan, calendar: calendar)
        let test = testWeek(position: position, fitness: projected, profile: profile, plan: plan, start: start, calendar: calendar)
        plan.update(WeekPlanner.plan(weekStart: start, position: position, targetTSS: target, profile: profile,
                                     avoiding: recent, test: test,
                                     status: .of(fitness: projected, focus: profile.focus), calendar: calendar))
      }
      // Fitness moves about a sixth of the way to the week's daily load each week.
      projected += (target / 7 - projected) * (1 - pow(1 - 1 / FitnessModel.fitnessDays, 7))
    }
    // Past weeks stay: progression reads them, and a week is a couple of kilobytes.
    plan.updatedAt = .now
    return plan
  }

  /// One cycle for a template rider of this focus and hours, for browsing before signing in. Fitness starts where
  /// those hours of endurance riding would hold it; the default week's days are scaled to the hours.
  public static func sample(focus: TrainingFocus, weeklyHours: Double, start: Date, calendar: Calendar = .training) -> TrainingPlan {
    let defaultMinutes = Double(AthleteProfile.defaultAvailability.values.reduce(0, +))
    let scale = weeklyHours * 60 / defaultMinutes
    let availability = AthleteProfile.defaultAvailability.mapValues { minutes in Int((Double(minutes) * scale / 15).rounded()) * 15 }
    let profile = AthleteProfile(focus: focus, weeklyHours: weeklyHours, availability: availability)
    let monday = calendar.startOfWeek(for: start)
    let fitness = weeklyHours * Periodization.startingTSSPerHour(focus: focus) / 7
    return extend(TrainingPlan(anchor: monday, weeks: []), profile: profile, fitness: fitness, today: monday, calendar: calendar)
  }

  /// The workouts of the two weeks before `start`, so a week never repeats the ones just ridden.
  static func recentTemplates(before start: Date, in plan: TrainingPlan, calendar: Calendar) -> Set<String> {
    let earlier = plan.weeks.filter { $0.start < start && calendar.days(from: $0.start, to: start) <= 14 }
    return Set(earlier.flatMap { $0.sessions.map(\.kind.templateID) })
  }

  /// After onboarding or a settings change: re-plan the rest of this week, keeping what's done.
  public static func regenerateCurrentWeek(
    _ plan: TrainingPlan, profile: AthleteProfile, fitness: Double, today: Date, calendar: Calendar = .training
  ) -> TrainingPlan {
    guard WorkoutLibrary.isLoaded else { return plan }
    var plan = plan
    let start = calendar.startOfWeek(for: today)
    let position = Periodization.position(of: start, anchor: plan.anchor, calendar: calendar)
    let target = Periodization.targetTSS(position: position, fitness: fitness, profile: profile)
    let test = testWeek(position: position, fitness: fitness, profile: profile, plan: plan, start: start, calendar: calendar)
    let fresh = WeekPlanner.plan(weekStart: start, position: position, targetTSS: target, profile: profile,
                                 avoiding: recentTemplates(before: start, in: plan, calendar: calendar), test: test,
                                 status: .of(fitness: fitness, focus: profile.focus), calendar: calendar)
    let todayStart = calendar.startOfDay(for: today)
    let kept = plan.week(containing: today)?.sessions.filter { $0.date < todayStart || $0.status == .completed } ?? []
    var week = fresh
    week.sessions = kept + fresh.sessions.filter { session in
      session.date >= todayStart && !kept.contains { calendar.isDate($0.date, inSameDayAs: session.date) }
    }
    plan.update(week)
    return extend(plan, profile: profile, fitness: fitness, today: today, regenerateFuture: true, calendar: calendar)
  }

  /// The test a week carries, if any: FTP at the start of every other cycle (and the first week when there's no history),
  /// an aerobic durability test in the build week of every fourth cycle.
  static func testWeek(
    position: CyclePosition, fitness: Double, profile: AthleteProfile, plan: TrainingPlan, start: Date, calendar: Calendar
  ) -> FitnessTest? {
    guard profile.includesTests else { return nil }
    let ftpTest: FitnessTest = profile.hasSmartTrainer ? .ramp : .ftp20
    let firstWeek = calendar.days(from: plan.anchor, to: start) < 7
    if firstWeek && fitness < 5 && profile.ftpOverride == nil { return ftpTest }
    if position.weekInCycle == 1 && position.cycle > 1 && position.cycle % 2 == 1 { return ftpTest }
    if position.cycle.isMultiple(of: 4) && position.weekInCycle == 3 { return .aerobicDurability }
    return nil
  }
}
