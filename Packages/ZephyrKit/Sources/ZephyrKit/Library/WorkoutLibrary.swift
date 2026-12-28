import Foundation
import Synchronization

/// Every structured ride Zephyr can plan, loaded from the catalog the Worker serves. Each one has an indoor (ERG) and
/// an outdoor variant, and every hard workout also comes in several lengths so a short day still gets its quality session.
public enum WorkoutLibrary {
  struct Index: Sendable {
    var catalog = WorkoutCatalog.empty
    var all: [WorkoutTemplate] = []
    var byID: [String: WorkoutTemplate] = [:]
    var byFamily: [String: [WorkoutTemplate]] = [:]
    var families: [WorkoutTemplate] = []
    var exercises: [String: Exercise] = [:]
    var sessions: [String: StrengthSessionTemplate] = [:]

    init() {}

    init(_ catalog: WorkoutCatalog) {
      self.catalog = catalog
      let base: [(WorkoutTemplate, Bool)] = catalog.workouts.compactMap { entry in
        guard let steps = try? WorkoutNotation.parse(entry.notation) else { return nil }
        let template = WorkoutTemplate(
          id: entry.id, name: entry.name, category: entry.category, summary: entry.summary, steps: steps,
          family: entry.family, test: entry.test, isLongRide: entry.longRide ?? false)
        return (template, entry.derivesLengths)
      }
      all = base.flatMap { template, scales in scales ? [template] + template.otherLengths() : [template] }
      byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      byFamily = Dictionary(grouping: all, by: \.family).mapValues { $0.sorted { $0.durationSec() < $1.durationSec() } }
      var seen = Set<String>()
      families = all.compactMap { [byFamily] template in
        guard seen.insert(template.family).inserted else { return nil }
        return byFamily[template.family]?.min { abs($0.durationMinutes() - 60) < abs($1.durationMinutes() - 60) }
      }
      exercises = Dictionary(catalog.exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      sessions = Dictionary(catalog.strengthSessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
  }

  private static let index = Mutex(Index())

  /// Replaces the library with a catalog; plans and lengths derive from it from then on.
  public static func load(_ catalog: WorkoutCatalog) {
    let built = Index(catalog)
    index.withLock { $0 = built }
  }

  static var current: Index { index.withLock { $0 } }

  public static var catalog: WorkoutCatalog { current.catalog }
  public static var isLoaded: Bool { !current.all.isEmpty }
  public static var version: String { current.catalog.version }

  /// Every workout at every length.
  public static var all: [WorkoutTemplate] { current.all }

  /// One template per workout, the length closest to an hour, in library order.
  public static var families: [WorkoutTemplate] { current.families }

  public static func template(id: String) -> WorkoutTemplate? { current.byID[id] ?? custom.withLock { $0[id] } }

  /// The rider's own workouts: found by id like any other, never picked by the planner or listed with the catalog's.
  private static let custom = Mutex([String: WorkoutTemplate]())

  /// Adds or replaces custom workouts; one that doesn't parse is left out.
  public static func register(_ workouts: [CustomWorkout]) {
    let templates = workouts.compactMap(\.template)
    custom.withLock { all in for template in templates { all[template.id] = template } }
  }

  public static func unregister(id: String) {
    _ = custom.withLock { $0.removeValue(forKey: id) }
  }

  public static func templates(in category: WorkoutCategory) -> [WorkoutTemplate] {
    all.filter { $0.category == category }
  }

  /// Every length of a workout, shortest first.
  public static func lengths(of family: String) -> [WorkoutTemplate] { current.byFamily[family] ?? [] }
}
