import Foundation

/// General whole-body strength work from the catalog: every exercise has a gym, home and no-equipment version.
public enum StrengthLibrary {
  public static var exercises: [Exercise] { WorkoutLibrary.catalog.exercises }
  public static var sessions: [StrengthSessionTemplate] { WorkoutLibrary.catalog.strengthSessions }

  public static func exercise(id: String) -> Exercise? { WorkoutLibrary.current.exercises[id] }
  public static func session(id: String) -> StrengthSessionTemplate? { WorkoutLibrary.current.sessions[id] }

  /// The phase's sessions for riders past the novice ones.
  public static func sessions(for phase: StrengthPhase) -> [StrengthSessionTemplate] {
    sessions.filter { $0.phase == phase && !$0.isNovice }
  }

  /// Sessions for riders new to lifting: 8–12 reps, no jumps.
  public static var novice: [StrengthSessionTemplate] { sessions.filter(\.isNovice) }

  /// Exercises of the same movement pattern, to swap in for one the rider can't do today.
  public static func alternatives(to exerciseID: String) -> [Exercise] {
    guard let pattern = exercise(id: exerciseID)?.pattern else { return [] }
    return exercises.filter { $0.pattern == pattern && $0.id != exerciseID }
  }

  /// The whole-body session whose load is closest to `tss`, for weather swaps that should keep the week's load.
  public static func closest(toTSS tss: Double, preferring phase: StrengthPhase) -> StrengthSessionTemplate? {
    let pool = sessions.filter { $0.phase != .mobility && $0.focus == .wholeBody && !$0.isNovice && $0.equipment == nil }
    let ranked = pool.sorted { lhs, rhs in
      let l = abs(lhs.estimatedTSS - tss) - (lhs.phase == phase ? 5 : 0)
      let r = abs(rhs.estimatedTSS - tss) - (rhs.phase == phase ? 5 : 0)
      return l < r
    }
    return ranked.first
  }
}
