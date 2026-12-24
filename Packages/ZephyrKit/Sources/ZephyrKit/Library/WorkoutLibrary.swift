import Foundation

/// Every structured ride Zephyr can plan, written in `WorkoutNotation`. Each one has an indoor (ERG) and an outdoor
/// variant, and every hard workout also comes in several lengths so a short day still gets its quality session.
public enum WorkoutLibrary {
  struct Entry {
    let id: String
    let name: String
    let category: WorkoutCategory
    let notation: String
    let summary: String
    let family: String?
    let test: FitnessTest?
    let longRide: Bool
    let scales: Bool

    init(
      _ id: String, _ name: String, _ category: WorkoutCategory, _ notation: String, _ summary: String,
      family: String? = nil, test: FitnessTest? = nil, longRide: Bool = false, scales: Bool? = nil
    ) {
      self.id = id
      self.name = name
      self.category = category
      self.notation = notation
      self.summary = summary
      self.family = family
      self.test = test
      self.longRide = longRide
      self.scales = scales ?? (family == nil && test == nil && !longRide && ![.recovery, .endurance, .test].contains(category))
    }
  }

  /// The written workouts, before the extra lengths.
  static let base: [(template: WorkoutTemplate, scales: Bool)] = entries.compactMap { entry in
    guard let steps = try? WorkoutNotation.parse(entry.notation) else {
      assertionFailure("Bad notation for \(entry.id): \(entry.notation)")
      return nil
    }
    let template = WorkoutTemplate(
      id: entry.id, name: entry.name, category: entry.category, summary: entry.summary, steps: steps,
      family: entry.family, test: entry.test, isLongRide: entry.longRide)
    return (template, entry.scales)
  }

  public static let all: [WorkoutTemplate] = base.flatMap { item in
    item.scales ? [item.template] + item.template.otherLengths() : [item.template]
  }

  private static let byID: [String: WorkoutTemplate] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
  private static let byFamily: [String: [WorkoutTemplate]] = Dictionary(grouping: all, by: \.family)
    .mapValues { $0.sorted { $0.durationSec() < $1.durationSec() } }

  public static func template(id: String) -> WorkoutTemplate? { byID[id] }

  public static func templates(in category: WorkoutCategory) -> [WorkoutTemplate] {
    all.filter { $0.category == category }
  }

  /// Every length of a workout, shortest first.
  public static func lengths(of family: String) -> [WorkoutTemplate] { byFamily[family] ?? [] }

  /// One template per workout, the length closest to an hour, in library order.
  public static let families: [WorkoutTemplate] = {
    var seen = Set<String>()
    return all.compactMap { template in
      guard seen.insert(template.family).inserted else { return nil }
      return lengths(of: template.family).min { abs($0.durationMinutes() - 60) < abs($1.durationMinutes() - 60) }
    }
  }()

  static var entries: [Entry] {
    recovery + endurance + enduranceVariety + tempo + tempoVariety + sweetSpot + sweetSpotVariety + threshold
      + thresholdVariety + vo2max + vo2maxVariety + anaerobic + anaerobicVariety + sprint + sprintVariety + torque + tests
  }
}
