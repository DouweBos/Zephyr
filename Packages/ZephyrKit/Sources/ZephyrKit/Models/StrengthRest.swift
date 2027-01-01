import Foundation

/// The rest before the next set, as long as the exercise's prescription says; none after the session's last set.
public struct StrengthRest: Hashable, Sendable {
  public let exerciseID: String
  public private(set) var endsAt: Date
  public private(set) var seconds: Int

  /// Rest after ticking off `setID`, while any set of an exercise not skipped is still to do; a swapped-in exercise
  /// rests as the one it replaced.
  public static func after(
    completing setID: UUID, in exercises: [ExerciseLog], template: StrengthSessionTemplate, at now: Date
  ) -> StrengthRest? {
    guard let log = exercises.first(where: { $0.sets.contains { $0.id == setID } }),
      log.sets.first(where: { $0.id == setID })?.completed == true,
      exercises.contains(where: { $0.skipped != true && $0.sets.contains { !$0.completed } }),
      let rest = template.exercises.first(where: { $0.exerciseID == (log.replaces ?? log.exerciseID) })?.restSec, rest > 0
    else { return nil }
    return StrengthRest(exerciseID: log.exerciseID, endsAt: now.addingTimeInterval(TimeInterval(rest)), seconds: rest)
  }

  /// Whole seconds left, never below zero.
  public func remaining(at now: Date) -> Int { max(0, Int(endsAt.timeIntervalSince(now).rounded(.up))) }
  public func isOver(at now: Date) -> Bool { now >= endsAt }

  public mutating func extend(by extra: Int) {
    endsAt.addTimeInterval(TimeInterval(extra))
    seconds += extra
  }
}
