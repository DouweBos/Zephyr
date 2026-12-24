import Foundation

/// Cyclist-specific strength work from the catalog: every exercise has a gym, home and no-equipment version.
public enum StrengthLibrary {
  public static var exercises: [Exercise] { WorkoutLibrary.catalog.exercises }
  public static var sessions: [StrengthSessionTemplate] { WorkoutLibrary.catalog.strengthSessions }

  public static func exercise(id: String) -> Exercise? { WorkoutLibrary.current.exercises[id] }
  public static func session(id: String) -> StrengthSessionTemplate? { WorkoutLibrary.current.sessions[id] }

  public static func sessions(for phase: StrengthPhase) -> [StrengthSessionTemplate] {
    sessions.filter { $0.phase == phase }
  }

  /// The session whose load is closest to `tss`, for weather swaps that should keep the week's load.
  public static func closest(toTSS tss: Double, preferring phase: StrengthPhase) -> StrengthSessionTemplate? {
    let pool = sessions.filter { $0.phase != .mobility }
    let ranked = pool.sorted { lhs, rhs in
      let l = abs(lhs.estimatedTSS - tss) - (lhs.phase == phase ? 5 : 0)
      let r = abs(rhs.estimatedTSS - tss) - (rhs.phase == phase ? 5 : 0)
      return l < r
    }
    return ranked.first
  }
}
