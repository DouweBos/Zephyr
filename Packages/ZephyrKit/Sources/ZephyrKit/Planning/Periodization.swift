import Foundation

/// Where a week sits in the never-ending sequence of four-week cycles.
public struct CyclePosition: Hashable, Sendable {
  /// 1-based.
  public let cycle: Int
  /// 1...4.
  public let weekInCycle: Int
  public let phase: TrainingPhase
}

/// Rolling pro-style periodization with no event: four-week cycles of base and build ending in a recovery week.
/// Odd cycles lean on base (and foundation strength), even cycles on build, so the emphasis rolls over.
public enum Periodization {
  public static let cycleLength = 4

  public static func phases(forCycle cycle: Int) -> [TrainingPhase] {
    cycle % 2 == 1 ? [.base, .base, .build, .recovery] : [.base, .build, .build, .recovery]
  }

  public static func position(of weekStart: Date, anchor: Date, calendar: Calendar = .training) -> CyclePosition {
    let weeks = max(0, calendar.days(from: calendar.startOfWeek(for: anchor), to: weekStart) / 7)
    let cycle = weeks / cycleLength + 1
    let weekInCycle = weeks % cycleLength + 1
    return CyclePosition(cycle: cycle, weekInCycle: weekInCycle, phase: phases(forCycle: cycle)[weekInCycle - 1])
  }

  /// The week's load target. It follows current fitness, nudged up every cycle, and is capped by the hours available
  /// and a safe ramp rate.
  public static func targetTSS(
    position: CyclePosition, fitness: Double, profile: AthleteProfile
  ) -> Double {
    let available = Double(Weekday.allCases.reduce(0) { $0 + profile.minutes(on: $1) }) / 60
    let hours = min(profile.weeklyHours, available)
    // About 60 TSS an hour is what a well-structured week averages; that's the ceiling.
    let ceiling = hours * 60
    // Without history, start from an easy week of the chosen hours.
    let baseline = fitness > 5 ? fitness * 7 : hours * 42
    let nudge = 1 + 0.025 * Double(min(position.cycle - 1, 6))
    let multiplier: Double = switch position.phase {
    case .base: position.weekInCycle == 1 ? 1.04 : 1.08
    case .build: position.weekInCycle == 3 ? 1.12 : 1.10
    case .recovery: 0.62
    }
    let rampCap = fitness > 5 ? (fitness + rampPoints(fitness: fitness)) * 7 * 1.05 : ceiling
    let target = baseline * multiplier * (position.phase == .recovery ? 1 : nudge)
    return min(target, ceiling, position.phase == .recovery ? target : rampCap).rounded()
  }

  /// Fitness points a week the load may climb: 4 for a low base, up to 8 once fitness is around 64, the upper end of
  /// the usual 5–8 coaching guidance.
  public static func rampPoints(fitness: Double) -> Double { min(8, max(4, fitness / 8)) }

  /// Quality sessions per week, by phase.
  public static func keySessionCount(for phase: TrainingPhase, availableDays: Int) -> Int {
    let wanted = switch phase {
    case .base: 1
    case .build: 2
    case .recovery: 0
    }
    return min(wanted, max(0, availableDays - 1))
  }

  public static func strengthCount(for phase: TrainingPhase, profile: AthleteProfile) -> Int {
    guard profile.strengthPerWeek > 0 else { return 0 }
    return switch phase {
    case .base: min(profile.strengthPerWeek, 2)
    case .build, .recovery: 1
    }
  }

  /// Which kinds of quality session the focus calls for in each phase; the planner rotates through them.
  public static func keyCategories(focus: TrainingFocus, phase: TrainingPhase) -> [WorkoutCategory] {
    switch (focus, phase) {
    case (_, .recovery): []
    case (.allRound, .base): [.sweetSpot, .tempo, .torque, .sweetSpot, .sprint]
    case (.allRound, .build): [.vo2max, .threshold, .anaerobic, .threshold]
    case (.climbing, .base): [.sweetSpot, .torque, .tempo]
    case (.climbing, .build): [.threshold, .vo2max, .sweetSpot, .threshold]
    case (.sprint, .base): [.sprint, .torque, .tempo, .sweetSpot]
    case (.sprint, .build): [.anaerobic, .sprint, .vo2max, .anaerobic]
    case (.endurance, .base): [.tempo, .torque, .sweetSpot]
    case (.endurance, .build): [.sweetSpot, .threshold, .tempo]
    }
  }
}
