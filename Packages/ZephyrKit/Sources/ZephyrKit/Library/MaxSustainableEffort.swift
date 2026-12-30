import Foundation

/// VO2max reps ridden at the rider's maximal sustainable effort, RPE-led with the trainer released, the % only a guide.
/// The backend decides which sessions offer it and flags their reps (`byFeel`); the rider's choice picks them.
extension WorkoutTemplate {
  /// The same session with its flagged reps at maximal sustainable effort; everything else as written.
  public func atMaxSustainableEffort() -> WorkoutTemplate {
    guard offersMaxSustainableEffort else { return self }
    var copy = self
    copy.indoor.steps = indoor.steps.map(Self.byFeel)
    copy.outdoor.steps = outdoor.steps.map(Self.byFeel)
    return copy
  }

  private static func byFeel(_ step: WorkoutStep) -> WorkoutStep {
    var rep = step
    if step.byFeel { rep.maxSustainable = true }
    return rep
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
