import Foundation

/// Lays out one week: a long ride, the quality sessions kept apart, strength on easy days, endurance filling the rest.
public enum WeekPlanner {
  /// Endurance riding averages about this much TSS an hour.
  static let enduranceTSSPerHour = 46.0

  public static func plan(
    weekStart: Date, position: CyclePosition, targetTSS: Double, profile: AthleteProfile,
    avoiding recent: Set<String> = [], calendar: Calendar = .training
  ) -> TrainingWeek {
    let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }
    var minutes = days.map { profile.minutes(on: Weekday(date: $0, calendar: calendar)) }
    let rideDays = days.indices.filter { minutes[$0] >= 30 }
    var sessions: [PlannedSession] = []
    let seed = position.cycle * 7 + position.weekInCycle
    var used = recent

    func add(_ template: WorkoutTemplate, day: Int, variant: RideVariant, note: String? = nil) {
      sessions.append(PlannedSession(
        date: days[day], kind: .ride(templateID: template.id, variant: variant), plannedTSS: template.tss(for: variant),
        durationMinutes: template.durationMinutes(for: variant), isKey: template.category.isKey, note: note))
      minutes[day] -= template.durationMinutes(for: variant)
      used.insert(template.id)
    }

    // Long ride on the roomiest day, Saturday winning ties.
    let longDay = rideDays.max { lhs, rhs in
      minutes[lhs] != minutes[rhs] ? minutes[lhs] < minutes[rhs] : abs(lhs - 5) > abs(rhs - 5)
    }

    // Quality sessions: not next to the long ride or each other, weekdays with room first.
    let keyCount = Periodization.keySessionCount(for: position.phase, availableDays: rideDays.count)
    var keyDays: [Int] = []
    let keyCandidates = rideDays.filter { $0 != longDay && minutes[$0] >= 45 }
    for _ in 0..<keyCount {
      let ranked = keyCandidates.filter { !keyDays.contains($0) }.sorted { score($0, keyDays, longDay, minutes) > score($1, keyDays, longDay, minutes) }
      guard let day = ranked.first else { break }
      keyDays.append(day)
    }
    let categories = Periodization.keyCategories(focus: profile.focus, phase: position.phase)
    for (k, day) in keyDays.sorted().enumerated() where !categories.isEmpty {
      let category = categories[(seed + k) % categories.count]
      let variant: RideVariant = profile.hasSmartTrainer && day < 5 ? .indoor : .outdoor
      let desired = min(minutes[day], profile.focus == .climbing || profile.focus == .endurance ? 95 : 80)
      if let template = pick(category, max: minutes[day], desired: desired, variant: variant, seed: seed + k, avoid: used) {
        add(template, day: day, variant: variant)
      }
    }

    // Strength on easy days, never the day before a quality session.
    let strengthCount = Periodization.strengthCount(for: position.phase, profile: profile)
    let strengthPool = strengthTemplates(for: position, profile: profile)
    let strengthCandidates = days.indices
      .filter { !keyDays.contains($0) && $0 != longDay && minutes[$0] >= 40 }
      .sorted { lhs, rhs in
        let l = keyDays.contains(lhs + 1) ? 1 : 0, r = keyDays.contains(rhs + 1) ? 1 : 0
        return l != r ? l < r : minutes[lhs] > minutes[rhs]
      }
    var strengthDays: [Int] = []
    for day in strengthCandidates where strengthDays.count < strengthCount {
      if strengthDays.contains(where: { abs($0 - day) < 2 }) { continue }
      strengthDays.append(day)
    }
    if strengthDays.count < strengthCount, let fallback = keyDays.first(where: { minutes[$0] >= 40 }) {
      strengthDays.append(fallback)
    }
    for (k, day) in strengthDays.sorted().enumerated() where !strengthPool.isEmpty {
      let template = strengthPool[(seed + k) % strengthPool.count]
      sessions.append(PlannedSession(
        date: days[day], kind: .strength(templateID: template.id), plannedTSS: template.estimatedTSS,
        durationMinutes: template.durationMinutes, isKey: false))
      minutes[day] -= template.durationMinutes
    }

    var remaining = targetTSS - sessions.reduce(0) { $0 + $1.plannedTSS }

    if let longDay {
      let share = position.phase == .recovery ? 0.3 : 0.38
      let desired = max(60, min(minutes[longDay], Int(targetTSS * share / enduranceTSSPerHour * 60)))
      let category: WorkoutCategory = profile.focus == .endurance && position.phase == .build ? .tempo : .endurance
      if let template = pick(.endurance, max: minutes[longDay], desired: desired, variant: .outdoor, seed: seed, avoid: used)
        ?? pick(category, max: minutes[longDay], desired: desired, variant: .outdoor, seed: seed, avoid: used) {
        add(template, day: longDay, variant: .outdoor, note: "Long ride")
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

    return TrainingWeek(
      start: calendar.startOfDay(for: weekStart), phase: position.phase, cycle: position.cycle,
      weekInCycle: position.weekInCycle, targetTSS: targetTSS,
      sessions: sessions.sorted { $0.date != $1.date ? $0.date < $1.date : $0.isKey && !$1.isKey })
  }

  private static func score(_ day: Int, _ keyDays: [Int], _ longDay: Int?, _ minutes: [Int]) -> Double {
    var score = Double(min(minutes[day], 120))
    if let longDay, abs(longDay - day) == 1 { score -= 150 }
    if keyDays.contains(where: { abs($0 - day) <= 1 }) { score -= 300 }
    if day == 1 || day == 3 { score += 25 }
    return score
  }

  static func strengthTemplates(for position: CyclePosition, profile: AthleteProfile) -> [StrengthSessionTemplate] {
    switch position.phase {
    case .base:
      let foundation = StrengthLibrary.sessions(for: .foundation)
      // Sprinters get the power session in rotation; everyone else alternates A and B.
      return profile.focus == .sprint ? foundation : foundation.filter { $0.id != "str-power" || position.cycle.isMultiple(of: 2) }
    case .build: return StrengthLibrary.sessions(for: .maintenance)
    case .recovery: return StrengthLibrary.sessions(for: .mobility)
    }
  }

  /// Templates that fit `max`, closest to `desired`; rotates among the best few so weeks don't repeat.
  static func pick(
    _ category: WorkoutCategory, max: Int, desired: Int, variant: RideVariant, seed: Int, avoid: Set<String>
  ) -> WorkoutTemplate? {
    let fitting = WorkoutLibrary.templates(in: category).filter { $0.durationMinutes(for: variant) <= max }
    guard !fitting.isEmpty else { return nil }
    let ranked = fitting.sorted { abs($0.durationMinutes(for: variant) - desired) < abs($1.durationMinutes(for: variant) - desired) }
    let fresh = ranked.prefix(4).filter { !avoid.contains($0.id) }
    let pool = fresh.isEmpty ? Array(ranked.prefix(3)) : Array(fresh.prefix(3))
    return pool[abs(seed) % pool.count]
  }
}
