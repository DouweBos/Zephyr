import Foundation

/// Lays out one week: a long ride, the quality sessions kept apart, strength on easy days, endurance filling the rest.
public enum WeekPlanner {
  /// Endurance riding averages about this much TSS an hour.
  static let enduranceTSSPerHour = 46.0

  public static func plan(
    weekStart: Date, position: CyclePosition, targetTSS: Double, profile: AthleteProfile,
    avoiding recent: Set<String> = [], test: FitnessTest? = nil, calendar: Calendar = .training
  ) -> TrainingWeek {
    let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }
    var minutes = days.map { profile.minutes(on: Weekday(date: $0, calendar: calendar)) }
    let rideDays = days.indices.filter { minutes[$0] >= 30 }
    var sessions: [PlannedSession] = []
    let seed = position.cycle * 7 + position.weekInCycle
    // Rotation is by workout, not length: a 60- and a 90-minute version of last week's session still count as a repeat.
    var used = Set(recent.map { WorkoutLibrary.template(id: $0)?.family ?? $0 })
    // The rider's nudges reweight choices inside the rules below; where a rule wins, the week says so.
    let limiter = profile.trainsLimiter == true ? profile.limiterFocus : nil
    let bias = (profile.trainingBias ?? .none).active(on: weekStart).leaning(on: limiter)
    var notes: [String] = []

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
    let keyCount = Periodization.keySessionCount(for: position.phase, focus: profile.focus, availableDays: rideDays.count)
    var keyDays: [Int] = []
    let keyCandidates = rideDays.filter { $0 != longDay && minutes[$0] >= 45 }
    for _ in 0..<keyCount {
      let ranked = keyCandidates.filter { !keyDays.contains($0) }.sorted { score($0, keyDays, longDay, minutes) > score($1, keyDays, longDay, minutes) }
      guard let day = ranked.first else { break }
      keyDays.append(day)
    }
    let baseRotation = Periodization.keyCategories(focus: profile.focus, phase: position.phase)
    let rotation = NudgedRotation(
      base: baseRotation, nudged: NudgePlanner.rotation(baseRotation, bias: bias, phase: position.phase, notes: &notes))
    let turn = ((position.cycle - 1) * Periodization.cycleLength + position.weekInCycle - 1) * 2
    for (k, day) in keyDays.sorted().enumerated() where !baseRotation.isEmpty {
      let variant: RideVariant = profile.hasSmartTrainer && day < 5 ? .indoor : .outdoor
      // Recovery weeks keep one short session: intensity held with less work keeps fitness.
      let room = position.phase == .recovery ? min(minutes[day], 50) : minutes[day]
      let aim = NudgePlanner.qualityMinutes(Self.qualityMinutes(focus: profile.focus), bias: bias)
      let desired = min(room, position.phase == .recovery ? 45 : aim)
      if k == 0, let test, test != .aerobicDurability, let template = testTemplate(test, max: minutes[day]) {
        add(template, day: day, variant: test == .ramp ? .indoor : variant, note: "Fitness test")
      } else if let template = (0..<baseRotation.count).lazy.compactMap({ step -> WorkoutTemplate? in
        // A short day may fit no session of its category; the next in the rotation keeps the quality day.
        let category = rotation.category(at: seed + k + step, turn: turn + k)
        return pick(category, max: room, desired: desired, variant: variant, seed: seed + k, avoid: used,
                    intensity: NudgePlanner.intensity(for: category, bias: bias, phase: position.phase, notes: &notes))
      }).first {
        add(template, day: day, variant: variant)
      }
    }

    // Strength on easy days, never the day before a quality session: its fatigue carries into the next day's ride.
    let strengthCount = NudgePlanner.strengthCount(
      Periodization.strengthCount(for: position.phase, profile: profile), bias: bias, phase: position.phase, profile: profile,
      notes: &notes)
    let strengthPool = strengthTemplates(for: position, profile: profile)
    let strengthCandidates = days.indices
      .filter { !keyDays.contains($0) && !keyDays.contains($0 + 1) && $0 != longDay && minutes[$0] >= 40 }
      .sorted { minutes[$0] > minutes[$1] }
    var strengthDays: [Int] = []
    for day in strengthCandidates where strengthDays.count < strengthCount {
      if strengthDays.contains(where: { abs($0 - day) < 2 }) { continue }
      strengthDays.append(day)
    }
    // Last resort: after a quality ride, at least 3 hours apart, which spares the strength gains.
    var afterRide: Set<Int> = []
    if strengthDays.count < strengthCount,
       let fallback = keyDays.first(where: { minutes[$0] >= 40 && !keyDays.contains($0 + 1) && !strengthDays.contains($0) }) {
      strengthDays.append(fallback)
      afterRide.insert(fallback)
    }
    for (k, day) in strengthDays.sorted().enumerated() where !strengthPool.isEmpty {
      let template = strengthPool[(seed + k) % strengthPool.count]
      sessions.append(PlannedSession(
        date: days[day], kind: .strength(templateID: template.id), plannedTSS: template.estimatedTSS,
        durationMinutes: template.durationMinutes, isKey: false,
        note: afterRide.contains(day) ? "After your ride, at least 3 hours apart" : nil))
      minutes[day] -= template.durationMinutes
    }

    var remaining = targetTSS - sessions.reduce(0) { $0 + $1.plannedTSS }

    if let longDay {
      let share = NudgePlanner.longRideShare(position.phase == .recovery ? 0.3 : 0.38, bias: bias, phase: position.phase,
                                             notes: &notes)
      let desired = max(60, min(minutes[longDay], Int(targetTSS * share / enduranceTSSPerHour * 60)))
      if let template = longRide(position: position, profile: profile, test: test, max: minutes[longDay], desired: desired,
                                 seed: seed, avoid: used) {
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
      if let template = pick(category, max: cap, desired: max(30, desired), variant: variant, seed: seed + day, avoid: used) {
        add(template, day: day, variant: variant)
      }
    }

    var week = TrainingWeek(
      start: calendar.startOfDay(for: weekStart), phase: position.phase, cycle: position.cycle,
      weekInCycle: position.weekInCycle, targetTSS: targetTSS,
      sessions: sessions.sorted { $0.date != $1.date ? $0.date < $1.date : $0.isKey && !$1.isKey })
    var seen = Set<String>()
    let unique = notes.filter { seen.insert($0).inserted }
    week.nudgeNotes = unique.isEmpty ? nil : unique
    return week
  }

  private static func score(_ day: Int, _ keyDays: [Int], _ longDay: Int?, _ minutes: [Int]) -> Double {
    var score = Double(min(minutes[day], 120))
    if let longDay, abs(longDay - day) == 1 { score -= 150 }
    if keyDays.contains(where: { abs($0 - day) <= 1 }) { score -= 300 }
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
    position: CyclePosition, profile: AthleteProfile, test: FitnessTest?, max: Int, desired: Int, seed: Int, avoid: Set<String>
  ) -> WorkoutTemplate? {
    if test == .aerobicDurability, let template = testTemplate(.aerobicDurability, max: max) { return template }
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
    intensity: Int = 0, matching: (WorkoutTemplate) -> Bool = { $0.test == nil && !$0.isLongRide }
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
