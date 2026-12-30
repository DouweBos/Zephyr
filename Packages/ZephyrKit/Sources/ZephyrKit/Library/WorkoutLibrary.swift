import Foundation
import Synchronization

/// Every structured ride Zephyr can plan, from the catalog the Worker serves: each one expanded there for indoor (ERG)
/// and outdoor, and every hard workout in several lengths. This only finds them by id.
public enum WorkoutLibrary {
  struct Index: Sendable {
    var catalog = WorkoutCatalog.empty
    var byID: [String: WorkoutTemplate] = [:]
    var byFamily: [String: [WorkoutTemplate]] = [:]
    var families: [WorkoutTemplate] = []
    var exercises: [String: Exercise] = [:]
    var sessions: [String: StrengthSessionTemplate] = [:]
    var zones: [Int: WorkoutCatalog.ZoneFeel] = [:]

    init() {}

    init(_ catalog: WorkoutCatalog) {
      self.catalog = catalog
      byID = Dictionary(catalog.workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      byFamily = Dictionary(grouping: catalog.workouts, by: \.family).mapValues { $0.sorted { $0.durationSec() < $1.durationSec() } }
      families = catalog.families.compactMap { [byID] in byID[$0] }
      exercises = Dictionary(catalog.exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      sessions = Dictionary(catalog.strengthSessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      zones = Dictionary(catalog.zones.map { ($0.index, $0) }, uniquingKeysWith: { first, _ in first })
    }
  }

  private static let index = Mutex(Index())

  /// Replaces the library with a catalog.
  public static func load(_ catalog: WorkoutCatalog) {
    let built = Index(catalog)
    index.withLock { $0 = built }
  }

  static var current: Index { index.withLock { $0 } }

  public static var catalog: WorkoutCatalog { current.catalog }
  public static var isLoaded: Bool { !current.catalog.workouts.isEmpty }
  public static var version: String { current.catalog.version }

  /// Every workout at every length.
  public static var all: [WorkoutTemplate] { current.catalog.workouts }

  /// One template per workout, the length closest to an hour, in library order.
  public static var families: [WorkoutTemplate] { current.families }

  public static func template(id: String) -> WorkoutTemplate? { current.byID[id] ?? custom.withLock { $0[id] } }

  /// The rider's own workouts: found by id like any other, never picked by the planner or listed with the catalog's.
  private static let custom = Mutex([String: WorkoutTemplate]())

  /// Adds or replaces custom workouts as the backend expanded them; one it couldn't is left out.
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

  /// A power zone and how it should feel, from the catalog's table (the app's zones before it's loaded).
  public static func zone(_ index: Int) -> WorkoutCatalog.ZoneFeel {
    if let served = current.zones[index] { return served }
    let zone = PowerZones.all[min(max(index, 1), PowerZones.all.count) - 1]
    return WorkoutCatalog.ZoneFeel(index: zone.index, name: zone.name, lower: zone.lower, upper: zone.upper, rpe: [1, 10], heartRate: nil)
  }
}
