import Foundation

/// VO2max reps ridden at the rider's maximal sustainable effort, RPE-led with the trainer released, the % only a guide:
/// the session-RPE alternative to a fixed % of FTP for riders whose VO2max power sits off the usual ratio [E1] [E3].
extension WorkoutTemplate {
  /// Reps from this target up are VO2max work; shorter reps than `minimumSeconds` stay on ERG (sprint-like bursts).
  static let maxSustainableTarget = 1.05
  static let maxSustainableMinimumSeconds = 30

  /// A VO2max session (not a test) with at least one rep that can be ridden by feel.
  public var offersMaxSustainableEffort: Bool {
    category == .vo2max && test == nil && !isCustom && steps.contains(where: Self.ridesByFeel)
  }

  /// The same session with its VO2max reps at maximal sustainable effort; everything else as written.
  public func atMaxSustainableEffort() -> WorkoutTemplate {
    guard offersMaxSustainableEffort else { return self }
    var copy = self
    copy.steps = steps.map { step in
      guard Self.ridesByFeel(step) else { return step }
      var rep = step
      rep.maxSustainable = true
      return rep
    }
    return copy
  }

  static func ridesByFeel(_ step: WorkoutStep) -> Bool {
    !step.isRamp && !step.allOut && !step.freeRide && step.target >= maxSustainableTarget
      && step.durationSec >= maxSustainableMinimumSeconds
  }
}

extension AthleteProfile {
  public func ridesAtMaxSustainableEffort(_ template: WorkoutTemplate) -> Bool {
    template.offersMaxSustainableEffort && (maxSustainableFamilies ?? []).contains(template.family)
  }

  /// The session as this rider rides it: VO2max reps by feel when they chose that for its family.
  public func asRidden(_ template: WorkoutTemplate) -> WorkoutTemplate {
    ridesAtMaxSustainableEffort(template) ? template.atMaxSustainableEffort() : template
  }

  /// Kept per family, so every length of the session and every replan keeps the choice.
  public mutating func setMaxSustainableEffort(_ on: Bool, for family: String) {
    var families = Set(maxSustainableFamilies ?? [])
    if on { families.insert(family) } else { families.remove(family) }
    maxSustainableFamilies = families.isEmpty ? nil : families.sorted()
  }
}
