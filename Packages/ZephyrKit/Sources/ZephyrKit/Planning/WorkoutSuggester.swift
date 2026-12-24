import Foundation

/// Other workouts that would do the same job today, for the rider who wants something different.
public enum WorkoutSuggester {
  /// One length per workout in the same category, the closest to `minutes` that fits it, nearest first. Long-ride
  /// workouts only swap for other long-ride workouts; tests never swap.
  public static func alternatives(to template: WorkoutTemplate, minutes: Int, variant: RideVariant) -> [WorkoutTemplate] {
    guard template.test == nil else { return [] }
    let distance = { (candidate: WorkoutTemplate) in abs(candidate.durationMinutes(for: variant) - minutes) }
    let fitting = WorkoutLibrary.templates(in: template.category).filter { candidate in
      candidate.test == nil && candidate.isLongRide == template.isLongRide
        && candidate.durationMinutes(for: variant) <= minutes + 5
    }
    return Dictionary(grouping: fitting, by: \.family).compactMap { $0.value.min { distance($0) < distance($1) } }
      .sorted { distance($0) != distance($1) ? distance($0) < distance($1) : $0.family < $1.family }
  }

  /// The next workout after the current one among the close alternatives, wrapping round, so repeated shuffles cycle.
  public static func next(after template: WorkoutTemplate, minutes: Int, variant: RideVariant) -> WorkoutTemplate? {
    let all = alternatives(to: template, minutes: minutes, variant: variant)
    guard let closest = all.first else { return nil }
    let near = all.filter { abs($0.durationMinutes(for: variant) - minutes) <= abs(closest.durationMinutes(for: variant) - minutes) + 15 }
      .sorted { $0.family < $1.family }
    guard near.count > 1 || near.first?.family != template.family else { return nil }
    let index = near.firstIndex { $0.family > template.family } ?? 0
    return near[index].family == template.family ? near[(index + 1) % near.count] : near[index]
  }
}
