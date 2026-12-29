import Foundation

/// Lays out one week: a long ride, the quality sessions kept apart, strength on easy days, endurance filling the rest.
public enum WeekPlanner {
  static let easingNote = "Easing back in after your break"
  /// Endurance riding averages about this much TSS an hour.
  static let enduranceTSSPerHour = 46.0
  /// Endurance rides carrying three sets of 3×30 s sprints, for the sprint focus.
  static let sprintFamily = "end-sprints"
  /// What a day two from another quality day loses for a less-trained rider: enough to prefer three days apart, never
  /// enough to put a quality session beside the long ride (150) or another one (300).
  static let lessTrainedSpacingPenalty = 100.0
  /// Sprint-focus endurance rides a week that carry sprints: the long ride and one more.
  static let sprintRidesPerWeek = 2

  public static func plan(
    weekStart: Date, position: CyclePosition, targetTSS: Double, profile: AthleteProfile,
    avoiding recent: Set<String> = [], test: FitnessTest? = nil, status: TrainingStatus = .trained,
    calendar: Calendar = .training
  ) -> TrainingWeek {
    let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }
    // Back from a break: less load, no test, at most one quality session and none in the ramp's first half.
    let ramp = profile.returnRamp(calendar: calendar).flatMap { $0.covers(weekStart: weekStart, calendar: calendar) ? $0 : nil }
    let targetTSS = ramp?.scaled(targetTSS, weekStart: weekStart, calendar: calendar) ?? targetTSS
    let test = ramp == nil ? test : nil
    var minutes = days.map { profile.minutes(on: Weekday(date: $0, calendar: calendar)) }
    let rideDays = days.indices.filter { minutes[$0] >= 30 }
    var sessions: [PlannedSession] = []
    let seed = position.cycle * 7 + position.weekInCycle
    // Rotation is by workout, not length: a 60- and a 90-minute version of last week's session still count as a repeat.
    var used = Set(recent.map { WorkoutLibrary.template(id: $0)?.family ?? $0 })
    // The rider's nudges reweight choices inside the rules below; where a rule wins, the week says so.
    let limiter = profile.limiter(on: weekStart)
    var notes: [String] = []
    let bias = NudgePlanner.capped(
      (profile.trainingBias ?? .none).active(on: weekStart).leaning(on: limiter), status: status, notes: &notes)

    func add(_ template: WorkoutTemplate, day: Int, variant: RideVariant, note: String? = nil, key: Bool? = nil) {
      sessions.append(PlannedSession(
        date: days[day], kind: .ride(templateID: template.id, variant: variant), plannedTSS: template.tss(for: variant),
        durationMinutes: template.durationMinutes(for: variant), isKey: key ?? template.category.isKey, note: note))
      minutes[day] -= template.durationMinutes(for: variant)
      used.insert(template.family)
    }

    // Long ride on the roomiest day, Saturday winning ties.
    let longDay = rideDays.max { lhs, rhs in
      minutes[lhs] != minutes[rhs] ? minutes[lhs] < minutes[rhs] : abs(lhs - 5) > abs(rhs - 5)
    }

    // Quality sessions: not next to the long ride or each other, weekdays with room first.
    let keyCount = min(Periodization.keySessionCount(
      for: position.phase, focus: profile.focus, cycle: position.cycle, availableDays: rideDays.count), ramp == nil ? 2 : 1)
    let keyDays = keyDays(
      count: keyCount, candidates: rideDays.filter {
        $0 != longDay && minutes[$0] >= 45 && ramp?.isEasy(days[$0], calendar: calendar) != true
      }, longDay: longDay, minutes: minutes, status: status)
    let baseRotation = Periodization.keyCategories(focus: profile.focus, phase: position.phase)
    let rotation = NudgedRotation(
      base: baseRotation, nudged: NudgePlanner.rotation(baseRotation, bias: bias, phase: position.phase, notes: &notes))
    let turn = ((position.cycle - 1) * Periodization.cycleLength + position.weekInCycle - 1) * 2
    let keptVO2max = NudgePlanner.keptVO2maxSlot(bias: bias, cycle: position.cycle, focus: profile.focus) { phase in
      min(Periodization.keySessionCount(for: phase, focus: profile.focus, cycle: position.cycle, availableDays: rideDays.count),
          ramp == nil ? 2 : 1)
    }
    for (k, day) in keyDays.sorted().enumerated() where !baseRotation.isEmpty {
      let variant: RideVariant = profile.hasSmartTrainer && day < 5 ? .indoor : .outdoor
      // Recovery weeks keep one short session: intensity held with less work keeps fitness.
      let room = position.phase == .recovery ? min(minutes[day], 50) : minutes[day]
      let aim = NudgePlanner.qualityMinutes(Self.qualityMinutes(focus: profile.focus), bias: bias)
      let desired = min(room, position.phase == .recovery ? 45 : aim)
      if k == 0, let test, test != .aerobicDurability, let template = testTemplate(test, max: minutes[day]) {
        add(template, day: day, variant: test == .ramp ? .indoor : variant, note: "Fitness test")
      } else if let (template, intensity) = (0..<baseRotation.count).lazy.compactMap({ step -> (WorkoutTemplate, Int)? in
        // A short day may fit no session of its category; the next in the rotation keeps the quality day.
        let keepsVO2max = step == 0 && keptVO2max.map { $0.week == position.weekInCycle && $0.slot == k } == true
        if keepsVO2max { notes.append(NudgePlanner.keptVO2maxNote) }
        let category = keepsVO2max ? .vo2max : rotation.category(at: seed + k + step, turn: turn + k)
        let intensity = NudgePlanner.intensity(for: category, bias: bias, phase: position.phase, notes: &notes)
        return pick(category, max: room, desired: desired, variant: variant, seed: seed + k, avoid: used, intensity: intensity)
          .map { ($0, intensity) }
      }).first {
        add(template, day: day, variant: variant)
        if intensity > 0 { sessions[sessions.count - 1].nudgedHarder = true }
      }
    }

    // Strength on easy days, never the day before a quality session: its fatigue carries into the next day's ride.
    let strengthCount = NudgePlanner.strengthCount(
      Periodization.strengthCount(for: position.phase, profile: profile), bias: bias, phase: position.phase, profile: profile,
      notes: &notes)
    sessions += strength(
      count: strengthCount, pool: strengthTemplates(for: position, profile: profile), days: days, keyDays: keyDays,
      longDay: longDay, minutes: &minutes, seed: seed)

    var remaining = targetTSS - sessions.reduce(0) { $0 + $1.plannedTSS }
    // Sprint focus: short sprints in long easy rides raise sprint power without an interval day's recovery cost.
    var sprintRides = profile.focus == .sprint && position.phase != .recovery ? sprintRidesPerWeek : 0

    if let longDay {
      let share = NudgePlanner.longRideShare(position.phase == .recovery ? 0.3 : 0.38, bias: bias, phase: position.phase,
                                             notes: &notes)
      let desired = max(60, min(minutes[longDay], Int(targetTSS * share / enduranceTSSPerHour * 60)))
      if let template = longRide(position: position, profile: profile, test: test, max: minutes[longDay], desired: desired,
                                 seed: seed, avoid: used, sprints: sprintRides > 0) {
        if template.family == sprintFamily { sprintRides -= 1 }
        // The long ride keeps its own slot even when it carries efforts; key sessions are already spaced around it.
        add(template, day: longDay, variant: .outdoor, note: template.test == nil ? "Long ride" : "Fitness test", key: false)
        remaining -= template.tss(for: .outdoor)
      }
    }

    // Endurance on what's left, spread by available time.
    let fillDays = rideDays.filter { !keyDays.contains($0) && $0 != longDay && minutes[$0] >= 30 }
    let fillMinutes = Double(fillDays.reduce(0) { $0 + minutes[$1] })
    for day in fillDays where remaining > 15 && fillMinutes > 0 {
      let share = remaining * Double(minutes[day]) / fillMinutes
      let desired = Int(share / enduranceTSSPerHour * 60)
      let beforeKey = keyDays.contains(day + 1)
      let category: WorkoutCategory = beforeKey || desired < 40 || position.phase == .recovery ? .recovery : .endurance
      let variant: RideVariant = profile.hasSmartTrainer && desired < 60 && day < 5 ? .indoor : .outdoor
      let cap = beforeKey ? min(minutes[day], 60) : minutes[day]
      let sprinted = category == .endurance && sprintRides > 0
        ? pick(.endurance, max: cap, desired: max(30, desired), variant: variant, seed: seed + day, avoid: used) {
            $0.family == sprintFamily && abs($0.durationMinutes(for: variant) - desired) <= 30
          }
        : nil
      if let sprinted {
        add(sprinted, day: day, variant: variant)
        sprintRides -= 1
      } else if let template = pick(category, max: cap, desired: max(30, desired), variant: variant, seed: seed + day, avoid: used) {
        add(template, day: day, variant: variant)
      }
    }

    return week(sessions, start: weekStart, position: position, targetTSS: targetTSS, ramp: ramp, notes: notes,
                calendar: calendar)
  }

  private static func keyDays(
    count: Int, candidates: [Int], longDay: Int?, minutes: [Int], status: TrainingStatus
  ) -> [Int] {
    var keyDays: [Int] = []
    for _ in 0..<count {
      let score = { (day: Int) in Self.score(day, keyDays, longDay, minutes, status: status) }
      let ranked = candidates.filter { !keyDays.contains($0) }.sorted { score($0) > score($1) }
      guard let day = ranked.first else { break }
      keyDays.append(day)
    }
    return keyDays
  }

  // swiftlint:disable:next function_parameter_count
  private static func week(
    _ sessions: [PlannedSession], start: Date, position: CyclePosition, targetTSS: Double, ramp: ReturnRamp?,
    notes: [String], calendar: Calendar
  ) -> TrainingWeek {
    var sessions = sessions
    if let ramp {
      for index in sessions.indices where sessions[index].note == nil && ramp.share(on: sessions[index].date, calendar: calendar) != nil {
        sessions[index].note = easingNote
      }
    }
    var week = TrainingWeek(
      start: calendar.startOfDay(for: start), phase: position.phase, cycle: position.cycle,
      weekInCycle: position.weekInCycle, targetTSS: targetTSS,
      sessions: sessions.sorted { $0.date != $1.date ? $0.date < $1.date : $0.isKey && !$1.isKey })
    var seen = Set<String>()
    let unique = notes.filter { seen.insert($0).inserted }
    week.nudgeNotes = unique.isEmpty ? nil : unique
    return week
  }

  // Places the week's strength sessions, mostly on easy days, and takes their time from `minutes`.
  // swiftlint:disable:next function_parameter_count
  private static func strength(
    count: Int, pool: [StrengthSessionTemplate], days: [Date], keyDays: [Int], longDay: Int?, minutes: inout [Int], seed: Int
  ) -> [PlannedSession] {
    var sessions: [PlannedSession] = []
    let strengthCandidates = days.indices
      .filter { !keyDays.contains($0) && !keyDays.contains($0 + 1) && $0 != longDay && minutes[$0] >= 40 }
      .sorted { minutes[$0] > minutes[$1] }
    var strengthDays: [Int] = []
    for day in strengthCandidates where strengthDays.count < count {
      if strengthDays.contains(where: { abs($0 - day) < 2 }) { continue }
      strengthDays.append(day)
    }
    // Last resort: after a quality ride, at least 3 hours apart, which spares the strength gains.
    var afterRide: Set<Int> = []
    if strengthDays.count < count,
       let fallback = keyDays.first(where: { minutes[$0] >= 40 && !keyDays.contains($0 + 1) && !strengthDays.contains($0) }) {
      strengthDays.append(fallback)
      afterRide.insert(fallback)
    }
    for (k, day) in strengthDays.sorted().enumerated() where !pool.isEmpty {
      let template = pool[(seed + k) % pool.count]
      sessions.append(PlannedSession(
        date: days[day], kind: .strength(templateID: template.id), plannedTSS: template.estimatedTSS,
        durationMinutes: template.durationMinutes, isKey: false,
        note: afterRide.contains(day) ? "After your ride, at least 3 hours apart" : nil))
      minutes[day] -= template.durationMinutes
    }
    return sessions
  }

  private static func score(_ day: Int, _ keyDays: [Int], _ longDay: Int?, _ minutes: [Int], status: TrainingStatus) -> Double {
    var score = Double(min(minutes[day], 120))
    if let longDay, abs(longDay - day) == 1 { score -= 150 }
    if keyDays.contains(where: { abs($0 - day) <= 1 }) { score -= 300 }
    // Less-trained riders recover more slowly from hard sessions: two easy days between them where the week allows.
    if status == .lessTrained, keyDays.contains(where: { abs($0 - day) == 2 }) { score -= lessTrainedSpacingPenalty }
    if day == 1 || day == 3 { score += 25 }
    return score
  }

  /// How long a quality session aims to be: longer for sustained-effort focuses, shorter on the on-ramps.
  static func qualityMinutes(focus: TrainingFocus) -> Int {
    switch focus {
    case .gettingStarted: 60
    case .comeback: 70
    case .climbing, .endurance: 95
    case .allRound, .sprint: 80
    }
  }

  static func strengthTemplates(for position: CyclePosition, profile: AthleteProfile) -> [StrengthSessionTemplate] {
    // Novices lift 8–12 reps before heavier loading: the on-ramps' first cycles use the novice sessions.
    if profile.focus.isOnRamp, position.cycle <= Periodization.onRampCycles, position.phase != .recovery,
       !StrengthLibrary.novice.isEmpty {
      return StrengthLibrary.novice
    }
    switch position.phase {
    case .base:
      let foundation = StrengthLibrary.sessions(for: .foundation)
      // Sprinters get the power session in rotation; the on-ramps never (its 4-rep heavy lifts are past novice
      // loading); everyone else alternates A and B.
      if profile.focus == .sprint { return foundation }
      if profile.focus.isOnRamp { return foundation.filter { $0.id != "str-power" } }
      return foundation.filter { $0.id != "str-power" || position.cycle.isMultiple(of: 2) }
    case .build: return StrengthLibrary.sessions(for: .maintenance)
    case .recovery: return StrengthLibrary.sessions(for: .mobility)
    }
  }

  /// The week's long ride: steady in recovery weeks, a long ride with efforts in the late build week, a durability
  /// test when one is due and there's room, endurance otherwise.
  static func longRide(
    position: CyclePosition, profile: AthleteProfile, test: FitnessTest?, max: Int, desired: Int, seed: Int, avoid: Set<String>,
    sprints: Bool = false
  ) -> WorkoutTemplate? {
    if test == .aerobicDurability, let template = DurabilityWork.template(for: profile, max: max) { return template }
    switch position.phase {
    case .recovery:
      return pick(.endurance, max: max, desired: desired, variant: .outdoor, seed: seed, avoid: avoid) { $0.intensityFactor() <= 0.70 }
    case .build where position.weekInCycle == 3:
      let categories = Set(Periodization.keyCategories(focus: profile.focus, phase: .build) + [.tempo])
      let efforts = categories.sorted { $0.rawValue < $1.rawValue }.compactMap { category in
        pick(category, max: max, desired: desired, variant: .outdoor, seed: seed, avoid: avoid) { $0.isLongRide }
      }.filter { $0.durationMinutes() >= Swift.min(desired, 120) }
      if !efforts.isEmpty { return efforts[abs(seed) % efforts.count] }
    default: break
    }
    if sprints, let template = pick(.endurance, max: max, desired: desired, variant: .outdoor, seed: seed, avoid: avoid, matching: {
      $0.family == sprintFamily && abs($0.durationMinutes() - desired) <= 30
    }) {
      return template
    }
    let category: WorkoutCategory = profile.focus == .endurance && position.phase == .build ? .tempo : .endurance
    return pick(.endurance, max: max, desired: desired, variant: .outdoor, seed: seed, avoid: avoid)
      ?? pick(category, max: max, desired: desired, variant: .outdoor, seed: seed, avoid: avoid)
  }

  static func testTemplate(_ test: FitnessTest, max: Int) -> WorkoutTemplate? {
    WorkoutLibrary.templates(in: .test).first { $0.test == test && $0.durationMinutes() <= max }
  }

  /// One length per workout, the one closest to `desired` that fits `max`; rotates among every workout about as close,
  /// skipping recent ones, so weeks don't repeat. Tests and long-ride workouts only come in through `matching`.
  static func pick(
    _ category: WorkoutCategory, max: Int, desired: Int, variant: RideVariant, seed: Int, avoid: Set<String>,
    intensity: Int = 0, matching: (WorkoutTemplate) -> Bool = { $0.test == nil && !$0.isLongRide && $0.family != sprintFamily }
  ) -> WorkoutTemplate? {
    let distance = { (template: WorkoutTemplate) in abs(template.durationMinutes(for: variant) - desired) }
    let fitting = WorkoutLibrary.templates(in: category).filter { $0.durationMinutes(for: variant) <= max && matching($0) }
    let best = Dictionary(grouping: fitting, by: \.family).compactMap { $0.value.min { distance($0) < distance($1) } }
      .sorted { distance($0) != distance($1) ? distance($0) < distance($1) : $0.id < $1.id }
    guard let closest = best.first else { return nil }
    // A harder or easier nudge keeps the harder or easier part of the candidates, all of the same category.
    let near = NudgePlanner.narrowed(best.filter { distance($0) <= distance(closest) + 10 }, intensity: intensity, variant: variant)
    let fresh = near.filter { !avoid.contains($0.family) }
    let pool = fresh.isEmpty ? near : fresh
    // A prime stride spreads consecutive seeds across the pool instead of walking it in order.
    return pool[abs(seed &* 7919) % pool.count]
  }
}
