import Foundation

/// How a ride followed its planned session, as the ride summary and the session's compliance card say it, and the
/// session's name. The backend's replan acts on the same verdict (spec/engine/replanning.md).
public enum SessionReview {
  public enum Verdict: Hashable, Sendable {
    /// Within the bounds: nothing else changes.
    case asPlanned
    /// Ridden much harder and needing recovery: tomorrow eases.
    case overdone
    /// A quality session at under half its load: ridden again later in the week.
    case cutShort
  }

  /// A workout started or dropped mid-ride is judged on its own part, not the free riding round it.
  public static func verdict(_ activity: Activity, for session: PlannedSession) -> Verdict {
    let tss = activity.sessionTSS ?? activity.tss ?? 0
    if tss >= overdoneReference(session) * overdoneShare, needsRecovery(activity) { return .overdone }
    // A race on an easy day is overdone whatever its load: it's high-intensity work the day was meant to recover from.
    if activity.eventResult?.kind == .race, !session.isKey, needsRecovery(activity) { return .overdone }
    if session.isKey, tss < session.plannedTSS * cutShortShare { return .cutShort }
    return .asPlanned
  }

  /// A custom workout swapped in is judged against the lighter of it and the session the week was planned around.
  static func overdoneReference(_ session: PlannedSession) -> Double {
    guard let swap = session.swap, swap.kind == .custom else { return session.plannedTSS }
    return min(session.plannedTSS, swap.originalTSS)
  }

  public static let overdoneShare = 1.5
  public static let cutShortShare = 0.5

  /// Threshold work and above needs 24–48 h; easy riding is back within a day unless it was a very long one.
  static func needsRecovery(_ activity: Activity) -> Bool {
    guard activity.strength == nil, let tss = activity.tss, tss > 0 else { return false }
    let hours = Double(activity.movingSec ?? activity.durationSec) / 3600
    let intensity = hours > 0 ? (tss / hours / 100).squareRoot() : 0
    return tss >= 100 || (intensity >= 0.85 && tss >= 30)
  }

  public static func name(of session: PlannedSession) -> String {
    switch session.kind {
    case .ride(let id, _): WorkoutLibrary.template(id: id)?.name ?? "the session"
    case .strength(let id): StrengthLibrary.session(id: id)?.name ?? "strength"
    }
  }
}
