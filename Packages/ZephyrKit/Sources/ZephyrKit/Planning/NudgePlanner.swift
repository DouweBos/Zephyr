import Foundation

/// How the week planner applies the rider's nudges. Nudges choose which sessions and how hard within a category; they
/// never change the week's load, the number of quality sessions or their spacing. Where a rule wins, it says so.
public enum NudgePlanner {
  /// Each step moves a category's share of the quality rotation by half its own weight.
  static let stepShare = 0.5
  /// Each endurance step moves the long ride's share of the week's load by this much.
  static let longRideShareStep = 0.04
  /// Each endurance step takes this much from a quality session's aim, down to the 45-minute floor.
  static let qualityMinutesStep = 10

  /// The step "much more VO2max" falls back to for less-trained riders: recreational riders gain at least as much from
  /// a more pyramidal week, so doubling the hardest sessions is kept for trained ones.
  static let lessTrainedVO2maxCap = 1

  /// The bias the week plans with: "much more VO2max" capped at more for less-trained riders.
  static func capped(_ bias: TrainingBias, status: TrainingStatus, notes: inout [String]) -> TrainingBias {
    guard status == .lessTrained, bias.amount(.vo2max) > lessTrainedVO2maxCap else { return bias }
    var capped = bias
    capped.setAmount(lessTrainedVO2maxCap, for: .vo2max)
    notes.append("More VO2max, not much more, until your fitness is higher: newer riders do as well on a more mixed week.")
    return capped
  }

  static let keptVO2maxNote = "Kept one VO2max session this block: a block keeps some of the hardest work."

  /// "VO2max to none" still leaves one VO2max session in each block that would have had any: the first slot the
  /// un-nudged rotation gives VO2max, as (week in cycle, quality slot). Never more than the plan would have had.
  static func keptVO2maxSlot(
    bias: TrainingBias, cycle: Int, focus: TrainingFocus, keyCount: (TrainingPhase) -> Int
  ) -> (week: Int, slot: Int)? {
    guard bias.amount(.vo2max) <= TrainingBias.range.lowerBound else { return nil }
    for week in 1...Periodization.cycleLength {
      let phase = Periodization.phases(forCycle: cycle)[week - 1]
      let rotation = Periodization.keyCategories(focus: focus, phase: phase)
      guard !rotation.isEmpty else { continue }
      let seed = cycle * 7 + week
      if let slot = (0..<keyCount(phase)).first(where: { rotation[(seed + $0) % rotation.count] == .vo2max }) {
        return (week, slot)
      }
    }
    return nil
  }

  /// The phase's quality rotation reweighted by the nudges. A phase's categories are never added to or emptied: a
  /// nudge reweights what the phase already calls for, and a rotation of two or more kinds keeps at least two.
  static func rotation(
    _ base: [WorkoutCategory], bias: TrainingBias, phase: TrainingPhase, notes: inout [String]
  ) -> [WorkoutCategory] {
    let nudged = NudgeFocus.allCases.filter { $0.hasIntensity && bias.amount($0) != 0 }
    guard !nudged.isEmpty, !base.isEmpty else { return base }
    // Weights in half-occurrences, so a single occurrence can halve.
    var order: [WorkoutCategory] = []
    var original: [WorkoutCategory: Int] = [:]
    for category in base {
      if original[category] == nil { order.append(category) }
      original[category, default: 0] += 2
    }
    var weight = original
    for focus in nudged {
      let present = order.filter { focus.categories.contains($0) }
      guard !present.isEmpty else {
        if bias.amount(focus) > 0 { notes.append(absentNote(focus, phase: phase)) }
        continue
      }
      for category in present {
        let occurrences = original[category, default: 0] / 2
        weight[category] = max(0, original[category, default: 0] + bias.amount(focus) * occurrences)
      }
    }
    // A rotation keeps its variety: what a nudge emptied comes back at half a share, the largest first.
    let minimum = min(2, order.count)
    while order.filter({ weight[$0, default: 0] > 0 }).count < minimum,
          let restored = order.filter({ weight[$0, default: 0] == 0 }).max(by: { original[$0, default: 0] < original[$1, default: 0] }) {
      weight[restored] = 1
      notes.append(keptNote(restored, phase: phase, single: order.count == 1))
    }
    return smoothRoundRobin(order: order, weight: weight)
  }

  /// Spreads each category through the rotation in proportion to its weight, deterministically.
  static func smoothRoundRobin(order: [WorkoutCategory], weight: [WorkoutCategory: Int]) -> [WorkoutCategory] {
    let total = order.reduce(0) { $0 + weight[$1, default: 0] }
    var current = Dictionary(uniqueKeysWithValues: order.map { ($0, 0) })
    var sequence: [WorkoutCategory] = []
    for _ in 0..<total {
      for category in order { current[category, default: 0] += weight[category, default: 0] }
      guard let next = order.max(by: { current[$0, default: 0] < current[$1, default: 0] }) else { break }
      current[next, default: 0] -= total
      sequence.append(next)
    }
    return sequence
  }

  /// The harder or easier step a quality session of `category` is picked with. Recovery weeks never go harder.
  static func intensity(for category: WorkoutCategory, bias: TrainingBias, phase: TrainingPhase, notes: inout [String]) -> Int {
    guard let focus = NudgeFocus.focus(of: category) else { return 0 }
    let step = bias.intensity(focus)
    if phase == .recovery && step > 0 {
      notes.append("Recovery week stays easy: harder \(focus.phrase) picks up next week.")
      return 0
    }
    return step
  }

  /// The share of candidates a harder or easier step keeps: half at one step, a third at two.
  static func narrowed(_ pool: [WorkoutTemplate], intensity: Int, variant: RideVariant) -> [WorkoutTemplate] {
    guard intensity != 0, pool.count > 1 else { return pool }
    let sorted = pool.sorted {
      $0.intensityFactor(for: variant) != $1.intensityFactor(for: variant)
        ? $0.intensityFactor(for: variant) < $1.intensityFactor(for: variant) : $0.id < $1.id
    }
    let keep = max(1, Int((Double(pool.count) / (abs(intensity) >= 2 ? 3 : 2)).rounded(.up)))
    return intensity > 0 ? Array(sorted.suffix(keep)) : Array(sorted.prefix(keep))
  }

  /// The long ride's share of the week's load. Recovery weeks keep theirs.
  static func longRideShare(_ share: Double, bias: TrainingBias, phase: TrainingPhase, notes: inout [String]) -> Double {
    let step = bias.amount(.endurance)
    guard step != 0 else { return share }
    if phase == .recovery {
      if step > 0 { notes.append("Recovery week keeps its shorter long ride.") }
      return share
    }
    return share + Double(step) * longRideShareStep
  }

  /// A quality session's aim: more endurance trims it, never below 45 minutes.
  static func qualityMinutes(_ minutes: Int, bias: TrainingBias) -> Int {
    let step = bias.amount(.endurance)
    guard step > 0 else { return minutes }
    return max(45, minutes - step * qualityMinutesStep)
  }

  /// Strength sessions this week: fewer on request, one more only in base and only up to two.
  static func strengthCount(_ count: Int, bias: TrainingBias, phase: TrainingPhase, profile: AthleteProfile,
                            notes: inout [String]) -> Int {
    let step = bias.amount(.strength)
    if step < 0 { return max(0, count + step) }
    guard step > 0 else { return count }
    guard profile.strengthPerWeek > 0 else { return count }
    guard phase == .base else {
      notes.append("\(phase.title) weeks keep one strength session: enough to hold what base built.")
      return count
    }
    guard count < 2 else {
      notes.append("Two strength sessions is the most a base week fits.")
      return count
    }
    return count + step
  }

  static func absentNote(_ focus: NudgeFocus, phase: TrainingPhase) -> String {
    switch phase {
    case .base: "No \(focus.phrase) in base weeks: more starts with build."
    case .build: "No \(focus.phrase) in this build for your focus."
    case .recovery: "Recovery week keeps its one short session."
    }
  }

  static func keptNote(_ category: WorkoutCategory, phase: TrainingPhase, single: Bool) -> String {
    single
      ? "Kept one \(NudgeFocus.phrase(category.title)) session: \(phase == .recovery ? "recovery weeks keep one short quality session" : "it's this phase's only kind")."
      : "Kept some \(NudgeFocus.phrase(category.title)): a block mixes at least two kinds of hard session."
  }
}

/// A day whose sessions a change to the plan rewrote, for showing the rider what moved.
public struct PlanDayChange: Hashable, Sendable, Identifiable {
  public let date: Date
  public let before: [String]
  public let after: [String]
  /// The day's first planned session after the change, for opening it; nil when the day is now a rest day.
  public var sessionID: String?
  public var id: Date { date }

  public init(date: Date, before: [String], after: [String], sessionID: String? = nil) {
    self.date = date
    self.before = before
    self.after = after
    self.sessionID = sessionID
  }

  /// Days from `from` on, up to `days` of them, whose planned sessions differ between the two plans.
  public static func changes(from old: TrainingPlan, to new: TrainingPlan, from start: Date, days: Int = 14,
                             calendar: Calendar = .training) -> [PlanDayChange] {
    let first = calendar.startOfDay(for: start)
    return (0..<days).compactMap { offset in
      guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
      let before = names(in: old, on: day, calendar: calendar)
      let after = names(in: new, on: day, calendar: calendar)
      let opens = new.week(containing: day)?.sessions(on: day, calendar: calendar).first { $0.status == .planned }?.id
      return before == after ? nil : PlanDayChange(date: day, before: before, after: after, sessionID: opens)
    }
  }

  static func names(in plan: TrainingPlan, on day: Date, calendar: Calendar) -> [String] {
    (plan.week(containing: day)?.sessions(on: day, calendar: calendar) ?? [])
      .filter { $0.status == .planned }
      .map { Replanner.name(of: $0) }
  }
}
