import Foundation

/// A workout the rider built, kept in the catalog's own notation so it rides, exports and plans like any other.
/// Targets are shares of FTP, so it follows the rider's FTP as it changes.
public struct CustomWorkout: Codable, Hashable, Sendable, Identifiable {
  public static let idPrefix = "custom-"

  public var id: String
  public var name: String
  public var notation: String
  public var notes: String
  public var updatedAt: Date

  public init(
    id: String = CustomWorkout.idPrefix + UUID().uuidString.lowercased(), name: String, notation: String, notes: String = "",
    updatedAt: Date = .now
  ) {
    self.id = id
    self.name = name
    self.notation = notation
    self.notes = notes
    self.updatedAt = updatedAt
  }

  public static func isCustom(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

  /// The workout as the library, the player and the planner see it; nil when the notation doesn't parse or is empty.
  public var template: WorkoutTemplate? {
    guard let steps = try? WorkoutNotation.parse(notation), !steps.isEmpty else { return nil }
    let category = WorkoutCategory.classify(steps)
    return WorkoutTemplate(id: id, name: name.isEmpty ? "Custom workout" : name, category: category,
                           summary: notes.isEmpty ? "Your own \(category.title.lowercased()) workout." : notes, steps: steps)
  }
}

extension WorkoutCategory {
  /// Least accumulated time in a category's intensity before it names the session, hardest first; below every one the
  /// session is endurance, or recovery when its IF is under `recoveryIF`.
  public static let classifyMinimumSec: [(WorkoutCategory, Int)] = [
    (.sprint, 30), (.anaerobic, 120), (.vo2max, 360), (.threshold, 600), (.torque, 600), (.sweetSpot, 900), (.tempo, 900),
  ]
  public static let recoveryIF = 0.60
  /// A category also needs this share of the time above endurance, so a few over-efforts don't rename threshold work.
  public static let classifyShare = 1.0 / 3

  /// Names a session by its hardest intensity ridden for long enough (the session-goal approach): warm-ups,
  /// cool-downs and free riding aren't the goal and don't count; general ramps count where they pass.
  public static func classify(_ steps: [WorkoutStep]) -> WorkoutCategory {
    var seconds: [WorkoutCategory: Int] = [:]
    for step in steps where !step.isWarmupOrCooldown && !step.freeRide {
      guard step.kind == .ramp, step.durationSec > 1 else {
        seconds[category(of: step), default: 0] += step.durationSec
        continue
      }
      // A ramp counts second by second in the band it passes through.
      for second in 0..<step.durationSec {
        let fraction = step.powerLow + (step.powerHigh - step.powerLow) * Double(second) / Double(step.durationSec - 1)
        seconds[category(of: WorkoutStep(kind: .steady, durationSec: 1, powerLow: fraction)), default: 0] += 1
      }
    }
    // Short reps with shorter rests hold VO2 high whatever their % band, so a set long enough is VO2max work.
    let shortReps = ShortReps.find(in: steps)
    let repSeconds = shortReps.reduce(0) { $0 + $1.workSec }
    if repSeconds >= classifyMinimumSec.first(where: { $0.0 == .vo2max })!.1 {
      for run in shortReps {
        for step in run.work { seconds[category(of: step), default: 0] -= step.durationSec }
      }
      seconds[.vo2max, default: 0] += repSeconds
    }
    let hard = Double(seconds.filter { $0.key != .endurance && $0.key != .recovery }.values.reduce(0, +))
    if let named = classifyMinimumSec.first(where: { category, minimum in
      let time = seconds[category, default: 0]
      return time >= minimum && Double(time) >= hard * classifyShare
    }) { return named.0 }
    let probe = WorkoutTemplate(id: "\(CustomWorkout.idPrefix)probe", name: "", category: .endurance, summary: "", steps: steps)
    return probe.intensityFactor(for: .indoor) < recoveryIF ? .recovery : .endurance
  }

  /// One step's intensity as a category, on the library's bands: all-out steps are sprints up to 30 s and anaerobic
  /// beyond; hard low-cadence work is torque.
  static func category(of step: WorkoutStep) -> WorkoutCategory {
    let target = step.target
    if step.allOut { return step.durationSec <= 30 ? .sprint : .anaerobic }
    if let cadence = step.cadence, cadence <= 70, target >= 0.80, target < 1.06 { return .torque }
    switch target {
    case 1.50...: return .sprint
    case 1.21..<1.50: return .anaerobic
    case 1.06..<1.21: return .vo2max
    case 0.95..<1.06: return .threshold
    case 0.84..<0.95: return .sweetSpot
    case 0.76..<0.84: return .tempo
    case 0.56..<0.76: return .endurance
    default: return .recovery
    }
  }
}
